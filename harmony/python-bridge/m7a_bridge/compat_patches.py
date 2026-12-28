"""HarmonyOS-side runtime compatibility patches (keeps upstream ``repo/`` untouched).

The harmonybrew CPython 3.12 runtime on HarmonyOS reports ``sys.platform == "linux"``
rather than ``"android"``, while upstream web-cloud helpers check
``sys.platform == "android"``.  This module patches those narrow call sites
idempotently without rewriting global ``sys.platform``:

  1. ``tools.dreamland.io.capture_frame``: route ``backend == "cloud"`` directly
     through ``Screenshot.take_screenshot`` instead of importing desktop
     ``selenium`` or reading ``controller.driver``.
  2. ``tools.dreamland.io.ocr_frame``: credit passive OCR wait time beyond
     ``ANDROID_OCR_BUDGET`` on non-``"android"`` platforms (excluding paused time).
  2b. ``tools.dreamland.io.has_overworld_hud``: recognize overworld screens even
      when top-right latency (``ms``) is absent (e.g. ``观景车厢`` with bottom-left
      ``Enter`` chat button).
  3. ``tools.dreamland.entry.reply_ellen_sms``: exit fullscreen ``全部任务`` /
     ``活动札记`` overlays with ``esc`` before opening the SMS hotkey so the
     epilogue hand-off does not spin waiting on the quest screen.
  4. ``tasks.weekly.unknowable._is_android``: return ``True`` so desktop-only
     takeover hints are omitted on HarmonyOS.
  5. ``tasks.base.task_steps.save_error_screenshot`` &
     ``utils.screenshot_util.save_error_screenshot``: return ``None`` (no desktop
     screenshot utility on HarmonyOS).
"""
from __future__ import annotations

import sys
import time
from typing import Any


_DREAMLAND_SUBMODULES = (
    "tools.dreamland.entry",
    "tools.dreamland.flow",
    "tools.dreamland.battle",
)


def _propagate_binding(attr_name: str, orig_fn: Any, new_fn: Any, module_names: tuple[str, ...]) -> None:
    for mod_name in module_names:
        sub = sys.modules.get(mod_name)
        if sub is not None and getattr(sub, attr_name, None) is orig_fn:
            setattr(sub, attr_name, new_fn)


def install_dreamland_compat(io_mod: Any | None = None) -> bool:
    """Patch ``tools.dreamland.io`` for HarmonyOS web-cloud execution."""
    if io_mod is None:
        import tools.dreamland.io as io_mod  # type: ignore[no-redef]
    if getattr(io_mod, "_m7a_dreamland_compat_installed", False):
        return True

    orig_capture_frame = io_mod.capture_frame
    orig_ocr_frame = io_mod.ocr_frame
    orig_has_overworld_hud = getattr(io_mod, "has_overworld_hud", None)

    def harmony_capture_frame():
        from module.automation import auto
        from module.automation.screenshot import Screenshot
        from module.config import cfg

        io_mod.wait_out_pause()
        if io_mod.control_backend() != "cloud":
            return orig_capture_frame()
        # Web-cloud controller handles frame retries/reconnects and raises
        # WebCloudError with error codes; avoid the desktop selenium branch.
        result = Screenshot.take_screenshot(cfg.game_title_name)
        if not result:
            raise io_mod.GameUnavailable("无法截取游戏画面，请确认游戏窗口或云游戏会话可用")
        image, region, scale = result
        auto.screenshot, auto.screenshot_pos, auto.screenshot_scale_factor = image, region, scale
        bgr = io_mod.to_canonical_bgr(image)
        return io_mod.Frame(image=image, bgr=bgr, region=region, scale=scale)

    def harmony_ocr_frame(frame: Any, *, min_score: float = 0.65):
        io_mod.wait_out_pause()
        paused_before = io_mod.paused_seconds()
        started = time.monotonic()
        lines = orig_ocr_frame(frame, min_score=min_score)
        if getattr(io_mod.sys, "platform", None) != "android":
            paused_delta = max(0.0, io_mod.paused_seconds() - paused_before)
            pure_elapsed = (time.monotonic() - started) - paused_delta
            io_mod._credit_passive_wait(pure_elapsed - io_mod.ANDROID_OCR_BUDGET)
        return lines

    def harmony_has_overworld_hud(lines: Any) -> bool:
        if callable(orig_has_overworld_hud) and orig_has_overworld_hud(lines):
            return True
        for ln in lines:
            text = str(getattr(ln, "text", "") or "").strip()
            cx = float(getattr(ln, "cx", 0.0) or 0.0)
            cy = float(getattr(ln, "cy", 0.0) or 0.0)
            if cx <= 220 and cy >= 880 and text.lower() == "enter":
                return True
            if cx <= 420 and cy <= 80 and any(k in text for k in ("观景车厢", "派对车厢", "乘员车厢")):
                return True
            if cx <= 480 and "前往拓境探游" in text:
                return True
        return False

    io_mod.capture_frame = harmony_capture_frame
    io_mod.ocr_frame = harmony_ocr_frame
    _propagate_binding("capture_frame", orig_capture_frame, harmony_capture_frame, _DREAMLAND_SUBMODULES)
    _propagate_binding("ocr_frame", orig_ocr_frame, harmony_ocr_frame, _DREAMLAND_SUBMODULES)
    if callable(orig_has_overworld_hud):
        io_mod.has_overworld_hud = harmony_has_overworld_hud
        _propagate_binding("has_overworld_hud", orig_has_overworld_hud, harmony_has_overworld_hud, _DREAMLAND_SUBMODULES)
    io_mod._m7a_dreamland_compat_installed = True
    return True


def install_dreamland_entry_compat(entry_mod: Any | None = None) -> bool:
    """Fix ``reply_ellen_sms`` spinning when invoked from ``全部任务`` / ``活动札记``."""
    if entry_mod is None:
        import tools.dreamland.entry as entry_mod  # type: ignore[no-redef]
    if getattr(entry_mod, "_m7a_dreamland_entry_compat_installed", False):
        return True
    orig_reply = getattr(entry_mod, "reply_ellen_sms", None)
    if not callable(orig_reply):
        return False

    def harmony_reply_ellen_sms(
        *,
        max_seconds: float = 35.0,
        echo: Any = None,
        skip: bool | None = None,
    ) -> bool:
        log = echo or (lambda _m: None)
        do_skip = entry_mod.should_skip_story() if skip is None else bool(skip)
        if not do_skip:
            return orig_reply(max_seconds=max_seconds, echo=echo, skip=skip)

        started = entry_mod.work_clock()
        exited_overlay = False
        replied = False
        sms_idle = 0
        opened_phone_sms = False
        for _ in range(40):
            if entry_mod.work_clock() - started >= max_seconds:
                return replied
            frame = entry_mod.wait_for_frame(20.0)
            lines = entry_mod.ocr_frame(frame)
            text = entry_mod.joined_text(lines)
            if "应邀找到艾莲" in text:
                return True
            if "新消息通知" in text:
                break
            in_quest = "全部任务" in text
            if in_quest and "回旋" in text and "查看艾莲的短信" in text:
                raise entry_mod.EpilogueWalkRequired(
                    "主线 10 关已完成，尾声任务「『嗯呢』乐园交响·回旋」（查看艾莲的短信并应邀找到艾莲）"
                    "需要在「二相乐园-二维市」手动完成。请手动走完这段剧情对话后，再次运行本任务即可自动完成无尽模式、趣闻、帖子和领奖。"
                )
            in_journal = (
                "活动札记" in text
                or entry_mod.find_line(lines, "旅情事记", x_range=(0, 500), y_range=(0, 180)) is not None
            )
            if in_quest or in_journal:
                exited_overlay = True
                entry_mod.press_key("esc", hold=0.2)
                log("关闭任务/活动界面以打开艾莲短信")
                entry_mod.sleep_work(1.0)
                continue
            sms_tile = entry_mod.find_line(lines, "短信", exact=True, x_range=(1200, 1900))
            if sms_tile is not None and any(k in text for k in ("开拓等级", "均衡等级", "旅情事记")):
                entry_mod.click_xy(frame, sms_tile.cx, sms_tile.cy)
                opened_phone_sms = True
                log("在手机菜单点击「短信」")
                entry_mod.sleep_work(1.2)
                continue
            if "请选择联系人" in text:
                ellen = entry_mod.find_line(lines, "艾莲", x_range=(0, 520))
                if ellen is not None:
                    entry_mod.click_xy(frame, ellen.cx, ellen.cy)
                    log("在短信联系人列表点击「艾莲」")
                    entry_mod.sleep_work(1.5)
                    continue
                entry_mod.sleep_work(0.8)
                continue
            if "更换对话框" in text:
                # Fullscreen SMS chat pane (no "新消息通知" header): reply bars sit in
                # the bottom of the right pane with light background (>200 luminance).
                bgr = getattr(frame, "bgr", None)
                reply_line = None
                if bgr is not None:
                    for ln in lines:
                        if 580 <= ln.cx <= 1820 and 680 <= ln.cy <= 985 and len(ln.text) >= 2:
                            if ln.text in ("艾莲", "三月七", "穹", "星", "更换对话框", "筛选", "短信"):
                                continue
                            y0 = max(0, int(ln.cy) - 18)
                            y1 = min(bgr.shape[0], int(ln.cy) + 18)
                            x0 = max(0, int(ln.cx) - 80)
                            x1 = min(bgr.shape[1], int(ln.cx) + 80)
                            if y1 > y0 and x1 > x0 and float(bgr[y0:y1, x0:x1].mean()) > 195.0:
                                reply_line = ln
                                break
                if reply_line is not None:
                    entry_mod.click_xy(frame, reply_line.cx, reply_line.cy)
                    replied = True
                    sms_idle = 0
                    log(f"回复艾莲短信：{reply_line.text}")
                    entry_mod.sleep_work(2.0)
                    continue
                sms_idle += 1
                if sms_idle >= 3:
                    entry_mod.click_xy(frame, 1862, 48)
                    log("关闭已结束的艾莲短信界面")
                    entry_mod.sleep_work(1.4)
                    return replied
                entry_mod.sleep_work(1.0)
                continue
            if exited_overlay and not opened_phone_sms and not any(k in text for k in ("开拓等级", "均衡等级", "旅情事记")):
                entry_mod.press_key(entry_mod.message_hotkey(), hold=0.2)
                log("打开艾莲短信")
                entry_mod.sleep_work(1.2)
                # Stay in loop to handle fullscreen SMS list if hotkey opens it.
                exited_overlay = False
                opened_phone_sms = True
                continue
            break

        remaining = max(5.0, float(max_seconds) - (entry_mod.work_clock() - started))
        return orig_reply(max_seconds=remaining, echo=echo, skip=skip)

    entry_mod.reply_ellen_sms = harmony_reply_ellen_sms
    _propagate_binding("reply_ellen_sms", orig_reply, harmony_reply_ellen_sms, ("tools.dreamland.flow",))
    entry_mod._m7a_dreamland_entry_compat_installed = True
    return True


def install_unknowable_compat(unk_mod: Any | None = None) -> bool:
    """Ensure ``tasks.weekly.unknowable._is_android()`` returns ``True`` on HarmonyOS."""
    if unk_mod is None:
        import tasks.weekly.unknowable as unk_mod  # type: ignore[no-redef]
    if getattr(unk_mod, "_m7a_unknowable_compat_installed", False):
        return True
    if not callable(getattr(unk_mod, "_is_android", None)):
        return False

    def _harmony_is_android() -> bool:
        return True

    unk_mod._is_android = _harmony_is_android
    unk_mod._m7a_unknowable_compat_installed = True
    return True


def _noop_save_error_screenshot(logger: Any, **kwargs: Any) -> None:
    return None


def install_task_steps_compat(steps_mod: Any | None = None) -> bool:
    """Disable desktop error-screenshot capture in ``tasks.base.task_steps``."""
    if steps_mod is None:
        import tasks.base.task_steps as steps_mod  # type: ignore[no-redef]
    if getattr(steps_mod, "_m7a_task_steps_compat_installed", False):
        return True
    if not callable(getattr(steps_mod, "save_error_screenshot", None)):
        return False
    steps_mod.save_error_screenshot = _noop_save_error_screenshot
    steps_mod._m7a_task_steps_compat_installed = True
    return True


def install_screenshot_util_compat(util_mod: Any | None = None) -> bool:
    """Disable desktop error-screenshot capture in ``utils.screenshot_util``."""
    if util_mod is None:
        import utils.screenshot_util as util_mod  # type: ignore[no-redef]
    if getattr(util_mod, "_m7a_screenshot_util_compat_installed", False):
        return True
    if not callable(getattr(util_mod, "save_error_screenshot", None)):
        return False
    util_mod.save_error_screenshot = _noop_save_error_screenshot
    util_mod._m7a_screenshot_util_compat_installed = True
    return True


def install_all_compat_patches(*, include_task_modules: bool = True) -> dict[str, bool]:
    """Apply all HarmonyOS compatibility patches idempotently.

    ``tasks.weekly.unknowable`` and ``tasks.base.task_steps`` import
    ``module.automation.auto``, which requires the cloud controller factory to
    be installed first.  Call with ``include_task_modules=False`` during
    ``Core.load()`` and with ``include_task_modules=True`` from
    ``Core.set_controller()``.
    """
    patches: list[tuple[str, Any]] = [
        ("dreamland_io", install_dreamland_compat),
        ("dreamland_entry", install_dreamland_entry_compat),
        ("screenshot_util", install_screenshot_util_compat),
    ]
    if include_task_modules:
        patches.extend((
            ("unknowable", install_unknowable_compat),
            ("task_steps", install_task_steps_compat),
        ))
    report: dict[str, bool] = {}
    for name, fn in patches:
        try:
            report[name] = bool(fn())
        except Exception:  # noqa: BLE001 - compat patches must never block boot
            report[name] = False
    return report
