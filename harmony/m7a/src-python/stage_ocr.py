"""Stage ocr: run RapidOCR (ONNX Runtime) on a bundled test image."""
import json
import os
import sys
import time

import embed_bootstrap

fd = os.environ["PYEMBED_FILES_DIR"]
app_dir = os.path.dirname(os.path.abspath(__file__))
image = os.environ.get("M7A_TEST_IMAGE") or os.path.join(app_dir, "ocr-small.png")
lines = ["py-ocr start image=%s exists=%s" % (image, os.path.isfile(image))]
lines.append("python=%s platform=%s" % (sys.version.split()[0], sys.platform))


def rss_kb():
    try:
        with open("/proc/self/status", encoding="utf-8") as fh:
            for raw in fh:
                if raw.startswith("VmRSS:"):
                    return int(raw.split()[1])
    except OSError:
        pass
    return -1


print("\n".join(lines), flush=True)
t0 = time.time()
import cv2
import numpy
import onnxruntime
from rapidocr import RapidOCR

t_import = time.time() - t0
print("[ocr] import stack %.2fs rss=%dKB" % (t_import, rss_kb()), flush=True)
embed_bootstrap.set_status("running", "imported rapidocr %.2fs" % t_import, stage="import")

t0 = time.time()
ocr = RapidOCR()
t_init = time.time() - t0
print("[ocr] RapidOCR init %.2fs rss=%dKB" % (t_init, rss_kb()), flush=True)
embed_bootstrap.set_status("running", "RapidOCR init %.2fs" % t_init, stage="init")

t0 = time.time()
res = ocr(image)
t_infer = time.time() - t0
txts = list(getattr(res, "txts", []) or [])
scores = list(getattr(res, "scores", []) or [])
print("[ocr] infer %.2fs lines=%d rss=%dKB" % (t_infer, len(txts), rss_kb()), flush=True)
for i, txt in enumerate(txts[:30]):
    score = scores[i] if i < len(scores) else None
    print("  [%02d] %s %s" % (i, ("%.2f" % score) if score is not None else "", txt), flush=True)

summary = {
    "python": sys.version.split()[0],
    "image": image,
    "import_sec": round(t_import, 3),
    "init_sec": round(t_init, 3),
    "infer_sec": round(t_infer, 3),
    "rss_kb": rss_kb(),
    "lines": len(txts),
    "texts": txts[:100],
    "scores": [round(float(s), 4) for s in scores[:100]],
    "numpy": numpy.__version__,
    "cv2": cv2.__version__,
    "onnxruntime": onnxruntime.__version__,
}
out = os.path.join(fd, "py-ocr.txt")
with open(out, "w", encoding="utf-8") as fh:
    fh.write("\n".join(lines) + "\n")
    fh.write(json.dumps(summary, ensure_ascii=False, indent=2) + "\n")
print("[ocr] wrote " + out, flush=True)
embed_bootstrap.set_status("running", "OCR done in %.2fs" % t_infer, lines=len(txts))
