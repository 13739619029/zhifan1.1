package app.zhifan.lecture;

import android.app.Activity;
import android.os.Bundle;
import android.view.KeyEvent;
import android.view.View;
import android.webkit.WebChromeClient;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;

/**
 * 知返的 Android 外壳。
 *
 * 刻意做成"一个 WebView + 本地资源"：
 *  - 前端（含界面、课堂数据、板书图片、音频合成）全部打包进 assets/index.html；
 *  - 不请求网络、不申请麦克风/相机权限，因此安装时不会有任何权限弹窗；
 *  - 所有业务逻辑在页面里的 JS 中运行，断网也能完整演示。
 *
 * 这与桌面版是同一份构建产物（scripts/build_offline.py 生成），保证效果一致。
 */
public class MainActivity extends Activity {

    private WebView web;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);

        web = new WebView(this);
        WebSettings s = web.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setAllowFileAccess(true);
        s.setAllowContentAccess(true);
        // 音频是自动合成的，允许无手势播放，避免"点了开始却不出声"
        s.setMediaPlaybackRequiresUserGesture(false);
        s.setSupportZoom(false);
        s.setTextZoom(100);

        web.setWebViewClient(new WebViewClient());
        web.setWebChromeClient(new WebChromeClient());
        web.setBackgroundColor(0xFFF4F7FA);

        // 去掉长按选择与滚动条，观感更接近原生
        web.setLongClickable(false);
        web.setHorizontalScrollBarEnabled(false);
        web.setVerticalScrollBarEnabled(false);

        setContentView(web);
        web.loadUrl("file:///android_asset/index.html");
    }

    @Override
    public boolean onKeyDown(int keyCode, KeyEvent event) {
        if (keyCode == KeyEvent.KEYCODE_BACK && web != null && web.canGoBack()) {
            web.goBack();
            return true;
        }
        return super.onKeyDown(keyCode, event);
    }

    @Override
    protected void onDestroy() {
        if (web != null) {
            web.loadUrl("about:blank");
            web.destroy();
            web = null;
        }
        super.onDestroy();
    }
}
