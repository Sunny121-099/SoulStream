import com.soulstream.app.AppUpdateUrlPolicy;
import java.net.URL;

public final class AppUpdatePolicyProbe {
    private static void check(boolean value) { if (!value) throw new AssertionError(); }
    public static void main(String[] args) throws Exception {
        String old = "https://github.com/Sunny121-099/SoulStream/releases/download/v1.0.326/app-release.apk";
        String next = "https://github.com/craftedbysunny/SoulStream/releases/download/v1.0.326/app-release.apk";
        String tag = AppUpdateUrlPolicy.stableTag(old);
        check("v1.0.326".equals(tag));
        check(tag.equals(AppUpdateUrlPolicy.stableTag(next)));
        check(AppUpdateUrlPolicy.allowedRedirect(new URL(old), new URL(next), tag));
        URL cdn = new URL("https://release-assets.githubusercontent.com/github-production-release-asset/1358941411/fixture?sig=test");
        check(AppUpdateUrlPolicy.allowedRedirect(new URL(next), cdn, tag));
        check(!AppUpdateUrlPolicy.allowedRedirect(cdn, new URL(old), tag));
        for (String bad : new String[]{
            old.replace("Sunny121-099","other"), next.replace("SoulStream","AnotherProject"),
            next.replace("v1.0.326","v1.0.999"), next+"?bad=1", next+"#bad",
            next.replace("github.com","github.com.evil.test"),
            next.replace("github.com","user@github.com"),
            next.replace("https:","http:"), next.replace("github.com","github.com:444"),
            "https://release-assets.githubusercontent.com.evil.test/file",
            "https://user@release-assets.githubusercontent.com/file",
            "https://release-assets.githubusercontent.com:444/file"
        }) check(!AppUpdateUrlPolicy.allowedRedirect(new URL(old), new URL(bad), tag));
        check(AppUpdateUrlPolicy.stableTag(cdn.toExternalForm()) == null);
        System.out.println("AppUpdatePolicyProbe passed");
    }
}
