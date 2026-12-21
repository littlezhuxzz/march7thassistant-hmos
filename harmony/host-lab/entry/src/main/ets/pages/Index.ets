import { webview } from '@kit.ArkWeb';
import { BusinessError } from '@kit.BasicServicesKit';
import { common } from '@kit.AbilityKit';
import { HostRuntime } from '../host/HostRuntime';
import { HostConfig } from '../host/HostConfig';

@Entry
@Component
struct Index {
  @State private statusText: string = 'starting...';
  private controller: webview.WebviewController = new webview.WebviewController();
  private listenerScript: string = '';
  private bridgeScript: string = '';
  private timerId: number = -1;

  aboutToAppear(): void {
    const runtime: HostRuntime = HostRuntime.getInstance();
    try {
      const hostContext: common.Context | undefined = this.getUIContext().getHostContext();
      if (hostContext !== undefined) {
        runtime.init(hostContext as common.UIAbilityContext);
      }
    } catch (error) {
      console.error('M7AHost init context failed ' + (error as BusinessError).message);
    }
    this.listenerScript = runtime.getListenerScript();
    this.bridgeScript = runtime.getBridgeScript();
    runtime.ensureStarted();
    this.statusText = runtime.getStatusText();
    this.timerId = setInterval(() => {
      this.statusText = HostRuntime.getInstance().getStatusText();
    }, 1000);
    try {
      webview.WebviewController.setWebDebuggingAccess(true);
    } catch (error) {
      console.error('M7AHost setWebDebuggingAccess failed ' + (error as BusinessError).message);
    }
  }

  aboutToDisappear(): void {
    if (this.timerId >= 0) {
      clearInterval(this.timerId);
      this.timerId = -1;
    }
  }

  private handleControllerAttached(): void {
    const runtime: HostRuntime = HostRuntime.getInstance();
    try {
      const defaultUa: string = this.controller.getUserAgent();
      const matched: RegExpMatchArray | null = defaultUa.match(/Chrome\/(\d+)/);
      let major: number = 132;
      if (matched !== null) {
        const parsed: number = Number(matched[1]);
        if (!Number.isNaN(parsed)) {
          major = parsed;
        }
      }
      const desktopUa: string = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/' +
        major + '.0.0.0 Safari/537.36';
      this.controller.setCustomUserAgent(desktopUa);
      runtime.setUserAgent(desktopUa);
      console.info('M7AHost ua default=' + defaultUa + ' custom=' + desktopUa);
    } catch (error) {
      console.error('M7AHost setCustomUserAgent failed ' + (error as BusinessError).message);
    }
    runtime.attach(this.controller);
  }

  build() {
    Stack({ alignContent: Alignment.BottomStart }) {
      Web({ src: HostConfig.TARGET_URL, controller: this.controller })
        .width('100%')
        .height('100%')
        .javaScriptAccess(true)
        .domStorageAccess(true)
        .databaseAccess(true)
        .onlineImageAccess(true)
        .mediaPlayGestureAccess(false)
        .runJavaScriptOnDocumentStart([
          { script: this.listenerScript, scriptRules: [HostConfig.SCRIPT_RULE] },
          { script: this.bridgeScript, scriptRules: [HostConfig.SCRIPT_RULE] }
        ])
        .onControllerAttached(() => {
          this.handleControllerAttached();
        })
        .onPageBegin((event) => {
          HostRuntime.getInstance().onPageBegin(event.url);
        })
        .onPageEnd((event) => {
          HostRuntime.getInstance().onPageEnd(event.url);
        })
        .onTitleReceive((event) => {
          HostRuntime.getInstance().onTitle(event.title);
        })
        .onErrorReceive((event) => {
          if (event.request.isMainFrame()) {
            HostRuntime.getInstance().onMainFrameError(event.error.getErrorCode(), event.error.getErrorInfo());
          }
        })
        .onRenderExited((event) => {
          HostRuntime.getInstance().onRenderExited(String(event.renderExitReason));
        })
        .onRenderProcessNotResponding(() => {
          HostRuntime.getInstance().onRenderNotResponding();
        })
        .onRenderProcessResponding(() => {
          HostRuntime.getInstance().onRenderResponding();
        })

      Text(this.statusText)
        .fontSize(10)
        .fontColor('#FFFFFF')
        .backgroundColor('#99000000')
        .padding({ left: 8, right: 8, top: 3, bottom: 3 })
        .margin({ left: 8, bottom: 8 })
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .hitTestBehavior(HitTestMode.None)
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#000000')
  }
}
