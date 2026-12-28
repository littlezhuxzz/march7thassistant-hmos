// NAPI bridge that embeds CPython 3.12 inside a HarmonyOS HAP.
//
// Findings that drive this design (see notes/python-embed.md):
//   * dlopen() only works for libraries in the HAP native lib dir
//     (/data/storage/el1/bundle/libs/arm64 at runtime). Loading a .so from
//     filesDir fails the linker namespace check and crashes the process.
//   * libpython3.12.so.1.0 (with libintl.so.8 next to it) and every Python C
//     extension are therefore packaged in the HAP lib dir, flattened.
//   * Python runs on a dedicated owner thread; stdout/stderr are redirected
//     through a pipe and mirrored to hilog + filesDir/py-console.log.
//   * The first script runs on the owner thread; later scripts run on
//     short-lived worker threads that take the GIL with PyGILState_Ensure.

#include "napi/native_api.h"
#include <Python.h>
#include <dlfcn.h>
#include <hilog/log.h>
#include <pthread.h>
#include <unistd.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <sys/types.h>

#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <ctime>
#include <fstream>
#include <mutex>
#include <sstream>
#include <string>
#include <thread>
#include <vector>

#define TAG "PYEMBED"
#define LOGI(...) OH_LOG_Print(LOG_APP, LOG_INFO, 0x0000, TAG, __VA_ARGS__)
#define LOGE(...) OH_LOG_Print(LOG_APP, LOG_ERROR, 0x0000, TAG, __VA_ARGS__)

namespace {

// ------------------------------------------------------------------ state
struct PyApi {
    void* handle = nullptr;
    void (*configInitIsolated)(PyConfig*) = nullptr;
    void (*configClear)(PyConfig*) = nullptr;
    PyStatus (*configSetBytesString)(PyConfig*, const char**, const char*) = nullptr;
    PyStatus (*configSetString)(PyConfig*, const wchar_t**, const wchar_t*) = nullptr;
    void (*preConfigInitIsolated)(PyPreConfig*) = nullptr;
    PyStatus (*preInitialize)(const PyPreConfig*) = nullptr;
    PyStatus (*configSetBytesArgv)(PyConfig*, Py_ssize_t, char* const*) = nullptr;
    PyStatus (*initializeFromConfig)(const PyConfig*) = nullptr;
    int (*runSimpleStringFlags)(const char*, PyCompilerFlags*) = nullptr;
    void (*errPrint)(void) = nullptr;
    PyThreadState* (*evalSaveThread)(void) = nullptr;
    void (*evalRestoreThread)(PyThreadState*) = nullptr;
    PyGILState_STATE (*gilStateEnsure)(void) = nullptr;
    void (*gilStateRelease)(PyGILState_STATE) = nullptr;
    int (*finalizeEx)(void) = nullptr;
    PyObject* (*importModule)(const char*) = nullptr;
    PyObject* (*getAttrString)(PyObject*, const char*) = nullptr;
    PyObject* (*callFunction)(PyObject*, const char*, ...) = nullptr;
    void (*decRef)(PyObject*) = nullptr;
    PyStatus (*wideStringListAppend)(PyWideStringList*, const wchar_t*) = nullptr;
    wchar_t* (*decodeLocale)(const char*, size_t*) = nullptr;
    void (*memRawFree)(void*) = nullptr;
};

std::mutex g_mu;
std::condition_variable g_cv;
std::mutex g_scriptMu;
PyApi g_api;
std::string g_filesDir;
std::string g_libDir;
std::string g_firstScript;
std::string g_firstEnv;
bool g_ownerStarted = false;
bool g_ready = false;
bool g_stopRequested = false;
bool g_initFailed = false;
PyThreadState* g_mainTstate = nullptr;
std::mutex g_logMu;
int g_logFd = -1;
std::atomic<bool> g_consoleStarted{false};

// ---------------------------------------------------------------- helpers
std::string jsonEscape(const std::string& in) {
    std::string out;
    out.reserve(in.size() + 16);
    for (unsigned char c : in) {
        switch (c) {
            case '"': out += "\\\""; break;
            case '\\': out += "\\\\"; break;
            case '\n': out += "\\n"; break;
            case '\r': out += "\\r"; break;
            case '\t': out += "\\t"; break;
            default:
                if (c < 0x20) {
                    char buf[8];
                    snprintf(buf, sizeof(buf), "\\u%04x", c);
                    out += buf;
                } else {
                    out += static_cast<char>(c);
                }
        }
    }
    return out;
}

std::string dirOf(const std::string& path) {
    size_t pos = path.find_last_of('/');
    if (pos == std::string::npos) return ".";
    return path.substr(0, pos);
}

std::string computeLibDir() {
    Dl_info info{};
    if (dladdr(reinterpret_cast<void*>(&computeLibDir), &info) && info.dli_fname) {
        return dirOf(info.dli_fname);
    }
    return "";
}

std::string readFileTail(const std::string& path, size_t maxBytes) {
    std::ifstream in(path, std::ios::binary);
    if (!in) return "";
    in.seekg(0, std::ios::end);
    std::streamoff size = in.tellg();
    if (size <= 0) return "";
    std::streamoff start = size > static_cast<std::streamoff>(maxBytes) ? size - static_cast<std::streamoff>(maxBytes) : 0;
    in.seekg(start, std::ios::beg);
    std::string data(static_cast<size_t>(size - start), '\0');
    in.read(&data[0], static_cast<std::streamsize>(data.size()));
    data.resize(static_cast<size_t>(in.gcount()));
    return data;
}

void writeCStatus(const std::string& state, const std::string& message) {
    std::string filesDir;
    {
        std::lock_guard<std::mutex> lk(g_mu);
        filesDir = g_filesDir;
    }
    if (filesDir.empty()) return;
    std::string path = filesDir + "/py-status.json";
    std::string tmp = path + ".native.tmp";
    std::ofstream out(tmp, std::ios::binary | std::ios::trunc);
    if (!out) return;
    out << "{\"state\":\"" << jsonEscape(state) << "\",\"message\":\"" << jsonEscape(message)
        << "\",\"updated\":" << static_cast<long long>(time(nullptr)) << ",\"source\":\"native\"}";
    out.close();
    rename(tmp.c_str(), path.c_str());
}

// Mirror one line of Python console output to hilog and py-console.log.
void mirrorConsoleLine(const std::string& line) {
    {
        std::lock_guard<std::mutex> lk(g_logMu);
        if (g_logFd >= 0) {
            std::string out = line;
            if (out.empty() || out.back() != '\n') out += '\n';
            ssize_t n = write(g_logFd, out.data(), out.size());
            (void)n;
        }
    }
    size_t start = 0;
    const size_t chunk = 800;
    while (start < line.size()) {
        size_t len = std::min(chunk, line.size() - start);
        std::string part = line.substr(start, len);
        OH_LOG_Print(LOG_APP, LOG_INFO, 0x0000, TAG, "py> %{public}s", part.c_str());
        start += len;
    }
}

void* consoleThread(void* arg) {
    int fd = static_cast<int>(reinterpret_cast<intptr_t>(arg));
    char buf[4096];
    std::string pending;
    for (;;) {
        ssize_t n = read(fd, buf, sizeof(buf));
        if (n > 0) {
            pending.append(buf, static_cast<size_t>(n));
            size_t pos;
            while ((pos = pending.find('\n')) != std::string::npos) {
                std::string line = pending.substr(0, pos);
                pending.erase(0, pos + 1);
                mirrorConsoleLine(line);
            }
        } else if (n < 0) {
            if (errno == EINTR) continue;
            break;
        } else {
            break;
        }
    }
    if (!pending.empty()) mirrorConsoleLine(pending);
    close(fd);
    return nullptr;
}

void startConsoleCapture() {
    if (g_consoleStarted.exchange(true)) return;
    int fds[2];
    if (pipe(fds) != 0) {
        LOGE("pipe() failed for console capture");
        return;
    }
    // Redirect C-level stdout/stderr (Python's sys.stdout/sys.stderr use these).
    dup2(fds[1], STDOUT_FILENO);
    dup2(fds[1], STDERR_FILENO);
    close(fds[1]);
    pthread_t tid;
    if (pthread_create(&tid, nullptr, consoleThread, reinterpret_cast<void*>(static_cast<intptr_t>(fds[0]))) == 0) {
        pthread_detach(tid);
    } else {
        close(fds[0]);
    }
}

void openConsoleLog(const std::string& filesDir) {
    std::lock_guard<std::mutex> lk(g_logMu);
    if (g_logFd >= 0) return;
    g_logFd = open((filesDir + "/py-console.log").c_str(), O_CREAT | O_WRONLY | O_APPEND, 0644);
}

// ------------------------------------------------------------- libpython
template <typename T>
bool loadSym(void* handle, const char* name, T* out, std::string& err) {
    void* sym = dlsym(handle, name);
    if (!sym) {
        err = std::string("dlsym failed: ") + name;
        return false;
    }
    *out = reinterpret_cast<T>(sym);
    return true;
}

bool loadPythonApi(std::string& err) {
    if (g_api.handle != nullptr) return true;
    std::string libPath = g_libDir + "/libpython3.12.so.1.0";
    void* handle = dlopen(libPath.c_str(), RTLD_NOW | RTLD_GLOBAL);
    if (!handle) {
        const char* e = dlerror();
        err = std::string("dlopen(") + libPath + ") failed: " + (e ? e : "unknown");
        return false;
    }
    bool ok = true;
    ok = ok && loadSym(handle, "PyConfig_InitIsolatedConfig", &g_api.configInitIsolated, err);
    ok = ok && loadSym(handle, "PyConfig_Clear", &g_api.configClear, err);
    ok = ok && loadSym(handle, "PyConfig_SetBytesString", &g_api.configSetBytesString, err);
    ok = ok && loadSym(handle, "PyConfig_SetString", &g_api.configSetString, err);
    ok = ok && loadSym(handle, "PyPreConfig_InitIsolatedConfig", &g_api.preConfigInitIsolated, err);
    ok = ok && loadSym(handle, "Py_PreInitialize", &g_api.preInitialize, err);
    ok = ok && loadSym(handle, "PyConfig_SetBytesArgv", &g_api.configSetBytesArgv, err);
    ok = ok && loadSym(handle, "Py_InitializeFromConfig", &g_api.initializeFromConfig, err);
    ok = ok && loadSym(handle, "PyRun_SimpleStringFlags", &g_api.runSimpleStringFlags, err);
    ok = ok && loadSym(handle, "PyErr_Print", &g_api.errPrint, err);
    ok = ok && loadSym(handle, "PyEval_SaveThread", &g_api.evalSaveThread, err);
    ok = ok && loadSym(handle, "PyEval_RestoreThread", &g_api.evalRestoreThread, err);
    ok = ok && loadSym(handle, "PyGILState_Ensure", &g_api.gilStateEnsure, err);
    ok = ok && loadSym(handle, "PyGILState_Release", &g_api.gilStateRelease, err);
    ok = ok && loadSym(handle, "Py_FinalizeEx", &g_api.finalizeEx, err);
    ok = ok && loadSym(handle, "PyImport_ImportModule", &g_api.importModule, err);
    ok = ok && loadSym(handle, "PyObject_GetAttrString", &g_api.getAttrString, err);
    ok = ok && loadSym(handle, "PyObject_CallFunction", &g_api.callFunction, err);
    ok = ok && loadSym(handle, "Py_DecRef", &g_api.decRef, err);
    ok = ok && loadSym(handle, "PyWideStringList_Append", &g_api.wideStringListAppend, err);
    ok = ok && loadSym(handle, "Py_DecodeLocale", &g_api.decodeLocale, err);
    ok = ok && loadSym(handle, "PyMem_RawFree", &g_api.memRawFree, err);
    if (!ok) {
        dlclose(handle);
        return false;
    }
    g_api.handle = handle;
    LOGI("libpython loaded from %{public}s", libPath.c_str());

    return true;
}

bool pyStatusIsError(const PyStatus& status) {
    return status._type != 0;
}

std::string pyStatusText(const char* what, const PyStatus& status) {
    std::ostringstream oss;
    oss << what << " failed";
    if (status.func) oss << " in " << status.func;
    if (status.err_msg) oss << ": " << status.err_msg;
    return oss.str();
}

bool appendSearchPath(PyConfig& config, const std::string& path, std::string& err) {
    wchar_t* wide = g_api.decodeLocale(path.c_str(), nullptr);
    if (!wide) {
        err = "Py_DecodeLocale failed for " + path;
        return false;
    }
    PyStatus st = g_api.wideStringListAppend(&config.module_search_paths, wide);
    g_api.memRawFree(wide);
    if (pyStatusIsError(st)) {
        err = pyStatusText("PyWideStringList_Append", st);
        return false;
    }
    return true;
}

bool setWideConfig(PyConfig& config, wchar_t** field, const std::string& value, const char* what, std::string& err) {
    wchar_t* wide = g_api.decodeLocale(value.c_str(), nullptr);
    if (!wide) {
        err = std::string("Py_DecodeLocale failed for ") + what;
        return false;
    }
    PyStatus st = g_api.configSetString(&config, const_cast<const wchar_t**>(field), wide);
    g_api.memRawFree(wide);
    if (pyStatusIsError(st)) {
        err = pyStatusText(what, st);
        return false;
    }
    return true;
}

bool initPython(std::string& err) {
    std::string home = g_filesDir + "/python";
    std::string stdlibDir = home + "/lib/python3.12";
    std::string dynloadDir = stdlibDir + "/lib-dynload";
    std::string siteDir = stdlibDir + "/site-packages";

    // Runtime facts the Python bootstrap and app scripts read through os.environ.
    setenv("PYEMBED_LIBDIR", g_libDir.c_str(), 1);
    setenv("PYEMBED_FILES_DIR", g_filesDir.c_str(), 1);
    setenv("PYEMBED_HOME", home.c_str(), 1);

    PyPreConfig preConfig;
    g_api.preConfigInitIsolated(&preConfig);
    preConfig.utf8_mode = 1;
    PyStatus preStatus = g_api.preInitialize(&preConfig);
    if (pyStatusIsError(preStatus)) {
        err = pyStatusText("Py_PreInitialize", preStatus);
        return false;
    }

    PyConfig config;
    g_api.configInitIsolated(&config);
    config.write_bytecode = 1;
    config.site_import = 1;
    config.parse_argv = 0;
    config.use_environment = 0;
    config.user_site_directory = 0;
    config.isolated = 1;

    if (!setWideConfig(config, &config.home, home, "set home", err) ||
        !setWideConfig(config, &config.program_name, "python3", "set program_name", err)) {
        g_api.configClear(&config);
        return false;
    }
    // Deterministic sys.path: stdlib, (empty) lib-dynload, site-packages.
    config.module_search_paths_set = 1;
    if (!appendSearchPath(config, stdlibDir, err) ||
        !appendSearchPath(config, dynloadDir, err) ||
        !appendSearchPath(config, siteDir, err)) {
        g_api.configClear(&config);
        return false;
    }

    char arg0[] = "python3";
    char* argv[] = {arg0, nullptr};
    PyStatus st = g_api.configSetBytesArgv(&config, 1, argv);
    if (pyStatusIsError(st)) { err = pyStatusText("set argv", st); g_api.configClear(&config); return false; }

    st = g_api.initializeFromConfig(&config);
    g_api.configClear(&config);
    if (pyStatusIsError(st)) {
        err = pyStatusText("Py_InitializeFromConfig", st);
        return false;
    }
    LOGI("python initialized, home=%{public}s", home.c_str());
    return true;
}

// ----------------------------------------------------------- script runner
// Caller must hold the GIL. Runs embed_bootstrap.run_script(script, envJson),
// which catches Python exceptions and updates py-status.json itself.
void runScriptLocked(const std::string& script, const std::string& envJson) {
    // Call embed_bootstrap.run_script(script, envJson) through the C API.
    // (os.environ was snapshotted at Py_Initialize time, so post-init setenv()
    // is not visible to Python; pass the paths as real arguments instead.)
    PyObject* mod = g_api.importModule("embed_bootstrap");
    if (!mod) {
        LOGE("import embed_bootstrap failed");
        g_api.errPrint();
        writeCStatus("error", "import embed_bootstrap failed; see py-console.log");
        return;
    }
    PyObject* fn = g_api.getAttrString(mod, "run_script");
    if (!fn) {
        g_api.errPrint();
        g_api.decRef(mod);
        writeCStatus("error", "embed_bootstrap.run_script missing");
        return;
    }
    PyObject* res = g_api.callFunction(fn, "ss", script.c_str(), envJson.c_str());
    if (!res) {
        LOGE("embed_bootstrap.run_script raised");
        g_api.errPrint();
        writeCStatus("error", "embed_bootstrap.run_script raised; see py-console.log");
    } else {
        g_api.decRef(res);
    }
    g_api.decRef(fn);
    g_api.decRef(mod);
}

void ownerMain() {
    std::string filesDir;
    {
        std::lock_guard<std::mutex> lk(g_mu);
        filesDir = g_filesDir;
    }
    g_libDir = computeLibDir();
    openConsoleLog(filesDir);
    startConsoleCapture();
    writeCStatus("initializing", "loading libpython3.12.so.1.0 from HAP lib dir");
    LOGI("owner thread start, filesDir=%{public}s libDir=%{public}s", filesDir.c_str(), g_libDir.c_str());

    std::string err;
    if (!loadPythonApi(err) || !initPython(err)) {
        LOGE("python init failed: %{public}s", err.c_str());
        writeCStatus("error", "python init failed: " + err);
        std::lock_guard<std::mutex> lk(g_mu);
        g_initFailed = true;
        g_ownerStarted = false;
        return;
    }

    // Status semantics: "ready" means the interpreter is initialized and about
    // to run the first script.  The Python runner then sets "running" and
    // finally "ok"/"error"; a long-running first script (e.g. run_cloud.py
    // serve) therefore leaves the status at "running".  Do not overwrite it
    // after the script returns.
    writeCStatus("ready", "python runtime ready");

    // Import-time failures of embed_bootstrap happen here; stage scripts are
    // executed through embed_bootstrap so their tracebacks are captured.
    {
        std::lock_guard<std::mutex> lk(g_scriptMu);
        runScriptLocked(g_firstScript, g_firstEnv);
    }

    {
        std::lock_guard<std::mutex> lk(g_mu);
        g_ready = true;
    }
    g_cv.notify_all();

    // Give up the GIL while waiting; worker threads run queued scripts.
    g_mainTstate = g_api.evalSaveThread();

    std::unique_lock<std::mutex> lk(g_mu);
    g_cv.wait(lk, [] { return g_stopRequested; });
    lk.unlock();

    // Finalize from the thread that initialized the interpreter.
    std::lock_guard<std::mutex> sk(g_scriptMu);
    {
        std::lock_guard<std::mutex> lk2(g_mu);
        g_ready = false;
    }
    g_api.evalRestoreThread(g_mainTstate);
    g_mainTstate = nullptr;
    int rc = g_api.finalizeEx();
    {
        std::lock_guard<std::mutex> lk2(g_mu);
        g_ownerStarted = false;
        g_stopRequested = false;
    }
    writeCStatus(rc == 0 ? "stopped" : "error", rc == 0 ? "python finalized" : "Py_FinalizeEx failed");
}

void workerMain(std::string script, std::string envJson) {
    std::lock_guard<std::mutex> sk(g_scriptMu);
    {
        std::lock_guard<std::mutex> lk(g_mu);
        if (!g_ready || g_stopRequested) {
            LOGI("queued script skipped: runtime not ready/stopping (%{public}s)", script.c_str());
            return;
        }
    }
    PyGILState_STATE gil = g_api.gilStateEnsure();
    runScriptLocked(script, envJson);
    g_api.gilStateRelease(gil);
}

// --------------------------------------------------------------- NAPI glue
std::string napiString(napi_env env, napi_value value) {
    size_t len = 0;
    if (napi_get_value_string_utf8(env, value, nullptr, 0, &len) != napi_ok) return "";
    std::string out(len + 1, '\0');
    size_t copied = 0;
    napi_get_value_string_utf8(env, value, &out[0], len + 1, &copied);
    out.resize(copied);
    return out;
}

napi_value makeString(napi_env env, const std::string& value) {
    napi_value out;
    napi_create_string_utf8(env, value.c_str(), value.size(), &out);
    return out;
}

napi_value makeResult(napi_env env, bool ok, const std::string& message) {
    napi_value obj;
    napi_create_object(env, &obj);
    napi_value vok;
    napi_get_boolean(env, ok, &vok);
    napi_set_named_property(env, obj, "ok", vok);
    napi_set_named_property(env, obj, "message", makeString(env, message));
    return obj;
}

std::string resolveScript(const std::string& filesDir, const std::string& script) {
    if (script.empty()) return "";
    if (script[0] == '/') return script;
    return filesDir + "/python/app/" + script;
}

void ensureLibDir() {
    if (g_libDir.empty()) g_libDir = computeLibDir();
}

napi_value GetLibDir(napi_env env, napi_callback_info info) {
    (void)info;
    ensureLibDir();
    return makeString(env, g_libDir);
}

napi_value GetStatus(napi_env env, napi_callback_info info) {
    (void)info;
    std::string filesDir;
    {
        std::lock_guard<std::mutex> lk(g_mu);
        filesDir = g_filesDir;
    }
    if (filesDir.empty()) return makeString(env, "{\"state\":\"idle\",\"source\":\"native\"}");
    std::string data = readFileTail(filesDir + "/py-status.json", 128 * 1024);
    if (data.empty()) return makeString(env, "{\"state\":\"idle\",\"source\":\"native\"}");
    return makeString(env, data);
}

napi_value GetLog(napi_env env, napi_callback_info info) {
    (void)info;
    std::string filesDir;
    {
        std::lock_guard<std::mutex> lk(g_mu);
        filesDir = g_filesDir;
    }
    if (filesDir.empty()) return makeString(env, "");
    return makeString(env, readFileTail(filesDir + "/py-console.log", 128 * 1024));
}

std::string resolveLogFilesDir(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value argv[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr);
    if (argc >= 1) {
        std::string argDir = napiString(env, argv[0]);
        if (!argDir.empty()) return argDir;
    }
    std::lock_guard<std::mutex> lk(g_mu);
    return g_filesDir;
}

napi_value GetLogSize(napi_env env, napi_callback_info info) {
    std::string filesDir = resolveLogFilesDir(env, info);
    double size = 0.0;
    if (!filesDir.empty()) {
        std::string path = filesDir + "/py-console.log";
        struct stat st;
        if (stat(path.c_str(), &st) == 0 && st.st_size > 0) {
            size = static_cast<double>(st.st_size);
        }
    }
    napi_value out = nullptr;
    napi_create_double(env, size, &out);
    return out;
}

napi_value ClearLog(napi_env env, napi_callback_info info) {
    std::string filesDir = resolveLogFilesDir(env, info);
    if (filesDir.empty()) return makeResult(env, false, "filesDir is empty");
    std::string path = filesDir + "/py-console.log";
    std::lock_guard<std::mutex> lk(g_logMu);
    if (g_logFd >= 0) {
        if (ftruncate(g_logFd, 0) != 0) {
            return makeResult(env, false, std::string("ftruncate failed: ") + std::strerror(errno));
        }
        lseek(g_logFd, 0, SEEK_SET);
        return makeResult(env, true, "cleared");
    }
    if (truncate(path.c_str(), 0) != 0 && errno != ENOENT) {
        return makeResult(env, false, std::string("truncate failed: ") + std::strerror(errno));
    }
    return makeResult(env, true, "cleared");
}

napi_value StartPython(napi_env env, napi_callback_info info) {
    size_t argc = 3;
    napi_value argv[3] = {nullptr, nullptr, nullptr};
    napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr);
    if (argc < 2) return makeResult(env, false, "startPython(filesDir, scriptPath, envJson?) requires 2 args");
    std::string filesDir = napiString(env, argv[0]);
    std::string script = napiString(env, argv[1]);
    std::string envJson = argc >= 3 ? napiString(env, argv[2]) : "";
    if (filesDir.empty()) return makeResult(env, false, "filesDir is empty");
    script = resolveScript(filesDir, script);
    if (script.empty()) return makeResult(env, false, "scriptPath is empty");
    ensureLibDir();

    bool spawnOwner = false;
    bool queueWorker = false;
    {
        std::lock_guard<std::mutex> lk(g_mu);
        if (g_initFailed) {
            return makeResult(env, false, "python initialization previously failed; restart the app");
        }
        if (!g_ownerStarted) {
            g_filesDir = filesDir;
            g_firstScript = script;
            g_firstEnv = envJson;
            g_ownerStarted = true;
            g_ready = false;
            g_stopRequested = false;
            spawnOwner = true;
        } else if (g_ready) {
            queueWorker = true;
        } else {
            return makeResult(env, false, "python is still initializing");
        }
    }
    if (spawnOwner) {
        std::thread(ownerMain).detach();
        return makeResult(env, true, "owner thread started");
    }
    if (queueWorker) {
        std::thread(workerMain, script, envJson).detach();
        return makeResult(env, true, "queued on existing runtime");
    }
    return makeResult(env, false, "unexpected state");
}

napi_value RunPython(napi_env env, napi_callback_info info) {
    size_t argc = 2;
    napi_value argv[2] = {nullptr, nullptr};
    napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr);
    if (argc < 1) return makeResult(env, false, "runPython(scriptPath, envJson?) requires 1 arg");
    std::string filesDir;
    bool ready = false;
    {
        std::lock_guard<std::mutex> lk(g_mu);
        filesDir = g_filesDir;
        ready = g_ready && !g_stopRequested;
    }
    if (!ready) return makeResult(env, false, "python is not ready (call startPython first)");
    std::string script = napiString(env, argv[0]);
    std::string envJson = argc >= 2 ? napiString(env, argv[1]) : "";
    script = resolveScript(filesDir, script);
    if (script.empty()) return makeResult(env, false, "scriptPath is empty");
    std::thread(workerMain, script, envJson).detach();
    return makeResult(env, true, "queued");
}

napi_value StopPython(napi_env env, napi_callback_info info) {
    (void)info;
    {
        std::lock_guard<std::mutex> lk(g_mu);
        if (!g_ownerStarted) return makeResult(env, false, "python is not running");
        if (g_stopRequested) return makeResult(env, true, "stop already requested");
        g_stopRequested = true;
    }
    g_cv.notify_all();
    return makeResult(env, true, "stop requested");
}

EXTERN_C_START
napi_value Init(napi_env env, napi_value exports) {
    ensureLibDir();
    napi_property_descriptor desc[] = {
        {"getLibDir", nullptr, GetLibDir, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"startPython", nullptr, StartPython, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"runPython", nullptr, RunPython, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"stopPython", nullptr, StopPython, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"getStatus", nullptr, GetStatus, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"getLog", nullptr, GetLog, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"getLogSize", nullptr, GetLogSize, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"clearLog", nullptr, ClearLog, nullptr, nullptr, nullptr, napi_default, nullptr},
    };
    napi_define_properties(env, exports, sizeof(desc) / sizeof(desc[0]), desc);
    return exports;
}
EXTERN_C_END

}  // namespace

static napi_module entryModule = {
    .nm_version = 1,
    .nm_flags = 0,
    .nm_filename = nullptr,
    .nm_register_func = Init,
    .nm_modname = "entry",
    .nm_priv = ((void*)0),
    .reserved = {0},
};

extern "C" __attribute__((constructor)) void RegisterEntryModule(void) {
    napi_module_register(&entryModule);
}
