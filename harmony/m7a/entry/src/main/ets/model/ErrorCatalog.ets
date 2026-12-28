import { Tone } from './ThemeModels';

export enum ErrorFix {
  NONE = 'NONE',
  LOGS = 'LOGS',
  SETTINGS = 'SETTINGS',
  WEB_LOGIN = 'WEB_LOGIN',
  RUN_MODE = 'RUN_MODE',
  ENABLE_COMPATIBLE_MODE = 'ENABLE_COMPATIBLE_MODE'
}

export class ErrorInfo {
  code: string;
  title: string;
  advice: string;
  fix: ErrorFix;
  tone: Tone;

  constructor(code: string, title: string, advice: string, fix: ErrorFix, tone: Tone = Tone.ERROR) {
    this.code = code;
    this.title = title;
    this.advice = advice;
    this.fix = fix;
    this.tone = tone;
  }
}

export const COMMON_WEB_ERRORS: string[] = [
  'webview_not_logged_in',
  'webview_compatible_mode_required',
  'webview_render_failed',
  'webview_disconnected',
  'webview_pause_timeout',
  'webview_render_gone',
  'webview_no_frame',
  'webview_frame_failed',
  'webview_input_unresponsive',
  'webview_page_not_ready',
  'webview_bridge_mismatch',
  'cloud_time_exhausted',
  'cloud_paid_time_disabled',
  'cloud_queue_timeout',
  'cloud_mobile_data_disabled',
  'cloud_time_unreadable',
  'task_failed',
  'runtime_error'
];

export function resolveErrorInfo(code: string | null | undefined): ErrorInfo | null {
  if (code === undefined || code === null || code.length === 0) {
    return null;
  }
  switch (code) {
    case 'webview_not_logged_in':
      return new ErrorInfo(
        code,
        '需要登录云·星穹铁道',
        '云·星穹铁道网页版还没登录，或者登录已经过期。点击「登录云·星穹铁道」完成官服米哈游通行证登录后再开始。',
        ErrorFix.WEB_LOGIN,
        Tone.WARNING
      );
    case 'manual_action_required':
      return new ErrorInfo(
        code,
        '需要手动处理',
        '云游戏页面需要你手动完成登录、安全验证或关闭弹窗。打开官方页面处理后再重新开始。',
        ErrorFix.WEB_LOGIN,
        Tone.WARNING
      );
    case 'webview_compatible_mode_required':
      return new ErrorInfo(
        code,
        '需要开启兼容模式',
        '云·星穹铁道提示当前画面渲染不稳定，需要开启兼容模式。点击下方按钮开启兼容模式后重新开始；也可以在「设置 → 网页版」里调整。',
        ErrorFix.ENABLE_COMPATIBLE_MODE,
        Tone.WARNING
      );
    case 'webview_render_failed':
      return new ErrorInfo(
        code,
        '云游戏画面渲染失败',
        '已开启兼容模式，但系统 ArkWeb 仍未能稳定播放云游戏画面。可以检查网络或重启应用后再试。',
        ErrorFix.LOGS,
        Tone.ERROR
      );
    case 'webview_disconnected':
      return new ErrorInfo(
        code,
        '云游戏连接断开了',
        '可能是网络不稳定，或者这个账号在别处登录了云游戏。本轮已停止，检查网络后可以重新开始。',
        ErrorFix.LOGS,
        Tone.WARNING
      );
    case 'webview_pause_timeout':
      return new ErrorInfo(
        code,
        '离开太久，已自动结束',
        '任务暂停后超过 3 分钟没有回来，小助手已结束本轮并退出云游戏，免得白白用掉时长。回来后重新开始就行。',
        ErrorFix.NONE,
        Tone.WARNING
      );
    case 'webview_render_gone':
      return new ErrorInfo(
        code,
        '网页意外退出了',
        '系统内存紧张时可能会关掉网页渲染进程。本轮已停止，清理后台应用后重启小助手再开始。',
        ErrorFix.LOGS,
        Tone.ERROR
      );
    case 'webview_no_frame':
      return new ErrorInfo(
        code,
        '云游戏没有出画面',
        '进入游戏后一直没有画面，可能是网络不稳定或当前页面还在加载。检查网络后再试一次。',
        ErrorFix.LOGS,
        Tone.ERROR
      );
    case 'webview_frame_failed':
      return new ErrorInfo(
        code,
        '读不到云游戏画面',
        '小助手没能读到游戏画面，本轮已退出云游戏。请保持应用在前台亮屏后重试。',
        ErrorFix.LOGS,
        Tone.ERROR
      );
    case 'webview_input_unresponsive':
      return new ErrorInfo(
        code,
        '网页没有响应操作',
        '小助手的点按和按键在网页里没有生效，本轮已退出云游戏。可以打开官方页面确认是否有弹窗遮挡后重试。',
        ErrorFix.LOGS,
        Tone.ERROR
      );
    case 'webview_page_not_ready':
      return new ErrorInfo(
        code,
        '云·星穹铁道网页没能打开',
        '网页或桥接脚本一直没有加载完成。检查网络后，在「设置 → 网页版」点「重新检查」或刷新官方页面。',
        ErrorFix.SETTINGS,
        Tone.ERROR
      );
    case 'webview_bridge_mismatch':
      return new ErrorInfo(
        code,
        '云·星穹铁道网页改版了',
        '官方网页更新后，小助手暂时认不出页面结构，本轮已停止。请关注后续版本更新。',
        ErrorFix.LOGS,
        Tone.ERROR
      );
    case 'cloud_time_exhausted':
      return new ErrorInfo(
        code,
        '云游戏时长不够了',
        '云·星穹铁道的可用时长用完了。等有新的免费时长后再开始；有星云币时长又想用的话，在设置里打开「使用付费时长」。',
        ErrorFix.SETTINGS,
        Tone.WARNING
      );
    case 'cloud_paid_time_disabled':
      return new ErrorInfo(
        code,
        '需要使用星云币时长',
        '云·星穹铁道要求用星云币时长才能进入游戏，当前设置不允许。确定要用的话，在设置里打开「使用付费时长」。',
        ErrorFix.SETTINGS,
        Tone.WARNING
      );
    case 'cloud_queue_timeout':
      return new ErrorInfo(
        code,
        '排队时间太长',
        '排队超过了设置里的最长排队时间，本轮已停止。可以错开高峰再开始，或在设置里调大「最长排队时间」或设为「无限制」。',
        ErrorFix.SETTINGS,
        Tone.WARNING
      );
    case 'cloud_mobile_data_disabled':
      return new ErrorInfo(
        code,
        '正在使用移动数据',
        '设备现在使用的是移动数据，本轮已停止。连上 Wi-Fi 后再开始；确定要用流量的话，在设置里打开「允许使用移动数据」。',
        ErrorFix.SETTINGS,
        Tone.WARNING
      );
    case 'cloud_time_unreadable':
      return new ErrorInfo(
        code,
        '没读到云游戏时长',
        '已经登录了云·星穹铁道网页版，但读不到剩余时长。检查网络后再开始；反复出现请查看日志。',
        ErrorFix.LOGS,
        Tone.WARNING
      );
    case 'service_busy':
    case 'busy':
      return new ErrorInfo(
        code,
        '上一轮还没有完全退出',
        '请等几秒让当前任务完全收尾后再点击开始。',
        ErrorFix.NONE,
        Tone.WARNING
      );
    // 停在要用户自己处理的地方，不算出错（上游 android_task.py 的 WEBCLOUD_HANDOFFS）。
    case 'dreamland_epilogue_walk':
      return new ErrorInfo(
        code,
        '尾声「回旋」要自己跑图',
        '10 关剧情已经打完，还差尾声「回旋」。用手机游戏、电脑或云·星穹铁道 App 登录同一个账号，去「二相乐园-二维市」跟着任务找到艾莲，看完剧情再回来继续。',
        ErrorFix.NONE,
        Tone.WARNING
      );
    case 'unknowable_tomb_locked':
      return new ErrorInfo(
        code,
        '「谁人的陵寝」还没解锁',
        '先自己打完「消逝的帝国」「未来的预演」「冰冷的技术」「知识的中心」四关，小助手还不会打剧情关。解锁后再回来开始。',
        ErrorFix.NONE,
        Tone.WARNING
      );
    case 'unknowable_story_required':
      return new ErrorInfo(
        code,
        '「混沌涟漪」要自己打',
        '用手机游戏、电脑或云·星穹铁道 App 打完这段剧情和后面的对话，再回来继续。',
        ErrorFix.NONE,
        Tone.WARNING
      );
    case 'unknowable_timeout':
      return new ErrorInfo(
        code,
        '到单局时限了',
        '对局还留着，再开始会接着打。想一次打久一点，可以到「模拟宇宙·不可知域」把单局时限改长。',
        ErrorFix.NONE,
        Tone.WARNING
      );
    case 'task_failed':
      return new ErrorInfo(
        code,
        '任务执行失败',
        '本轮有步骤未能完成，请切换至「日志」页查看具体原因后重试。',
        ErrorFix.LOGS,
        Tone.ERROR
      );
    case 'runtime_error':
      return new ErrorInfo(
        code,
        '任务引擎运行异常',
        '内嵌 Python 任务核心出现异常，请前往「日志」页查看错误信息。',
        ErrorFix.LOGS,
        Tone.ERROR
      );
    case 'stopped':
    case 'cancelled':
    case 'success':
      return null;
    default:
      return new ErrorInfo(
        code,
        '运行遇到问题',
        '请前往「日志」页查看这一轮的详细记录（错误码：' + code + '）。',
        ErrorFix.LOGS,
        Tone.ERROR
      );
  }
}

export function errorFixLabel(fix: ErrorFix): string {
  switch (fix) {
    case ErrorFix.WEB_LOGIN:
      return '登录云·星穹铁道';
    case ErrorFix.ENABLE_COMPATIBLE_MODE:
      return '开启兼容模式';
    case ErrorFix.SETTINGS:
      return '去设置';
    case ErrorFix.LOGS:
      return '查看日志';
    default:
      return '';
  }
}
