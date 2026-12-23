package com.soulstream.app;

import java.net.URL;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/** Only the existing owner's old/new exact stable APK paths and GitHub's
 * release asset CDN can participate in an update transfer. */
public final class AppUpdateUrlPolicy {
    private static final Pattern ASSET = Pattern.compile(
        "https://github\\.com/(?i:Sunny121-099|craftedbysunny)/SoulStream/releases/download/" +
        "(v[0-9]+\\.[0-9]+\\.[0-9]+)/app-release\\.apk");
    private AppUpdateUrlPolicy() {}

    public static String stableTag(String value) {
        Matcher match = ASSET.matcher(value);
        return match.matches() ? match.group(1) : null;
    }

    private static boolean cdn(URL url) {
        return ("release-assets.githubusercontent.com".equals(url.getHost()) ||
                "objects.githubusercontent.com".equals(url.getHost())) &&
                secure(url) && !url.getPath().isEmpty();
    }

    private static boolean secure(URL url) {
        return "https".equals(url.getProtocol()) &&
            (url.getPort() == -1 || url.getPort() == 443) &&
            url.getUserInfo() == null && url.getRef() == null;
    }

    public static boolean allowed(URL url, String tag) {
        if (tag == null || !secure(url)) return false;
        return tag.equals(stableTag(url.toExternalForm())) || cdn(url);
    }

    public static boolean allowedRedirect(URL from, URL to, String tag) {
        if (!allowed(from, tag) || !allowed(to, tag)) return false;
        // A GitHub owner-rename redirect may only retain the exact version and
        // APK path; once in the signed release CDN do not bounce to web pages.
        return !cdn(from) || cdn(to);
    }
}
