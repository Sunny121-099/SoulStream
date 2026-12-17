"""Check the media permission dialog on a fresh Android preview install."""
import re
import subprocess
import sys
import time
from xml.etree import ElementTree

package = sys.argv[1]
if not package.startswith("com.soulstream.app.preview."):
    raise ValueError("This check requires a preview install")


def shell(*args, timeout=25):
    return subprocess.check_output(["adb", "shell", *args], text=True, timeout=timeout)


def permission_dump():
    # A cold emulator running the Flutter app can stall a package-service query.
    # Retry the read-only query, but still require the explicit ungranted state.
    for attempt in range(3):
        try:
            return shell("dumpsys", "package", package, timeout=45)
        except subprocess.TimeoutExpired:
            if attempt == 2:
                raise
            print(f"Permission report timed out (attempt {attempt + 1}); retrying", flush=True)
            time.sleep(3)


def screen():
    try:
        shell("uiautomator", "dump", "/data/local/tmp/ui.xml")
        return list(ElementTree.fromstring(shell("cat", "/data/local/tmp/ui.xml")).iter("node"))
    except (ElementTree.ParseError, subprocess.SubprocessError):
        return []


def locate(label, before_open=False):
    for _ in range(4):
        nodes = screen()
        if before_open and any("permissioncontroller" in n.get("package", "")
                               and "music" in n.get("text", "").lower() for n in nodes):
            raise AssertionError("Music permission requested before Local Music")
        for node in nodes:
            if label in "\n".join(node.get(k, "") for k in ("text", "content-desc", "resource-id")):
                return node
        time.sleep(1)
    return None


def tap(node):
    x1, y1, x2, y2 = map(int, re.findall(r"-?\d+", node.get("bounds")))
    shell("input", "tap", str((x1 + x2) // 2), str((y1 + y2) // 2))
    time.sleep(2)


shell("input", "keyevent", "KEYCODE_WAKEUP")
shell("wm", "dismiss-keyguard")
shell("am", "start", "-W", "-n", package + "/com.soulstream.app.MainActivity")
time.sleep(6)
assert "android.permission.READ_MEDIA_AUDIO: granted=false" in permission_dump()
library = locate("Library", before_open=True)
if library is None:
    sys.exit("::error::Could not locate the Library tab on the signed-out Home screen")
print("Home opened with no media access", flush=True)
tap(library)
local = locate("Local Music", before_open=True)
if local is None:
    sys.exit("::error::Could not find Local Music in the Library")
tap(local)
deny = locate("permission_deny_button")
assert deny is not None, "Android permission dialog missing after Local Music"
assert any("music" in n.get("text", "").lower() for n in screen()), "Wrong permission"
tap(deny)
assert locate("Grant & rescan") is not None, "Missing recovery after denial"
shell("input", "keyevent", "BACK")
time.sleep(2)
local = locate("Local Music", before_open=True)
assert local is not None, "Cannot return to Library"
tap(local)
assert locate("Grant & rescan", before_open=True) is not None, "Repeated permission prompt"
print("Music access first requested on Local Music. Denial and reopen passed.")
