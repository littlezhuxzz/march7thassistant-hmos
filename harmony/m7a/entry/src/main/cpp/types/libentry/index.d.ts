export interface PyResult {
  ok: boolean;
  message: string;
}

/** Directory holding the HAP's native libraries (where libpython and the
 *  Python extension modules live). Derivable in native code via dladdr. */
export const getLibDir: () => string;

/**
 * Start the embedded CPython runtime on a worker thread and run `scriptPath`.
 * `scriptPath` is absolute or relative to <filesDir>/python/app.
 * `envJson` is a JSON object of environment variables merged into os.environ
 * before the script runs (e.g. M7A_DATA_DIR, M7A_HOST_URL, ...).
 */
export const startPython: (filesDir: string, scriptPath: string, envJson: string) => PyResult;

/** Queue another script on the existing runtime (serialized, worker thread). */
export const runPython: (scriptPath: string, envJson: string) => PyResult;

/** Ask the runtime to finalize; poll getStatus() for "stopped". */
export const stopPython: () => PyResult;

/** Raw contents of <filesDir>/py-status.json (written by the Python side). */
export const getStatus: () => string;

/** Tail of <filesDir>/py-console.log (mirrored Python stdout/stderr). */
export const getLog: () => string;

/** Byte size of <filesDir>/py-console.log (0 if missing). */
export const getLogSize: (filesDir?: string) => number;

/** Safely truncate <filesDir>/py-console.log in place while keeping capture active. */
export const clearLog: (filesDir?: string) => PyResult;
