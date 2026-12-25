//! What WebView2 does as a browser and Harbor's page does not want, and its see-through ground.

use tauri::plugin::TauriPlugin;
use tauri::utils::config::ScrollBarStyle;
use tauri::{Config, WebviewWindow, Wry};

/// Scroll bars that float over the page, as on a Mac. Every web view of the app has to ask for
/// the same ones (browser_args.rs), or Windows refuses to open the second.
pub(crate) fn scroll_bars() -> tauri::webview::ScrollBarStyle {
    tauri::webview::ScrollBarStyle::FluentOverlay
}

pub(crate) fn use_overlay_scroll_bars(config: &mut Config) {
    for window in &mut config.app.windows {
        window.scroll_bar_style = ScrollBarStyle::FluentOverlay;
    }
}

/// Windows that show other people's pages, where a browser's keys are welcome.
const FOREIGN_PAGES: [&str; 2] = ["harbor-browser", "harbor-cf-solver"];

/// Ctrl+F, Ctrl+R, F5, Ctrl+P and the like belong to Harbor's page, not to the browser it runs
/// in. The page still gets the keys.
pub(crate) fn own_keys() -> TauriPlugin<Wry> {
    tauri::plugin::Builder::new("harbor-own-keys")
        .on_webview_ready(|webview| {
            if FOREIGN_PAGES.contains(&webview.label()) {
                return;
            }
            let result = webview.with_webview(|webview| {
                if let Err(error) = unsafe { refuse_browser_keys(&webview.controller()) } {
                    eprintln!("[harbor::windows] browser keys stay on: {error:?}");
                }
            });
            if let Err(error) = result {
                eprintln!("[harbor::windows] browser keys stay on: {error:?}");
            }
        })
        .build()
}

unsafe fn refuse_browser_keys(
    controller: &webview2_com::Microsoft::Web::WebView2::Win32::ICoreWebView2Controller,
) -> windows::core::Result<()> {
    use webview2_com::AcceleratorKeyPressedEventHandler;
    use webview2_com::Microsoft::Web::WebView2::Win32::ICoreWebView2AcceleratorKeyPressedEventArgs2;
    use windows::core::Interface;
    let handler = AcceleratorKeyPressedEventHandler::create(Box::new(|_, args| {
        if let Some(args) = args {
            args.cast::<ICoreWebView2AcceleratorKeyPressedEventArgs2>()?
                .SetIsBrowserAcceleratorKeyEnabled(false)?;
        }
        Ok(())
    }));
    let mut token = 0;
    controller.add_AcceleratorKeyPressed(&handler, &mut token)
}

/// The video is a window below the web view, so the web view must not paint a background.
pub(crate) fn make_transparent(window: &WebviewWindow) {
    let result = window.with_webview(|webview| unsafe {
        use webview2_com::Microsoft::Web::WebView2::Win32::{
            ICoreWebView2Controller2, COREWEBVIEW2_COLOR,
        };
        use windows::core::Interface;
        let applied = webview
            .controller()
            .cast::<ICoreWebView2Controller2>()
            .and_then(|controller| {
                controller.SetDefaultBackgroundColor(COREWEBVIEW2_COLOR {
                    A: 0,
                    R: 0,
                    G: 0,
                    B: 0,
                })
            });
        if let Err(error) = applied {
            eprintln!("[harbor::windows] transparent web view failed: {error:?}");
        }
    });
    if let Err(error) = result {
        eprintln!("[harbor::windows] transparent web view not scheduled: {error:?}");
    }
}
