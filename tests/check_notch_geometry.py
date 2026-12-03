"""Test notch placement without opening windows or changing display settings."""
from pathlib import Path
import subprocess
root = Path(__file__).resolve().parents[1]
fixture = r'''
import Cocoa
func L(_ key: String, _ args: CVarArg...) -> String { key }
func check(_ condition: Bool, _ message: String) {
    if !condition { print("FAIL: " + message); exit(1) }
}
let screen = CGRect(x: 2560, y: 231, width: 1512, height: 982)
let visible = CGRect(x: 2560, y: 231, width: 1512, height: 950)
let left = CGRect(x: 2560, y: 1181, width: 650, height: 32)
let right = CGRect(x: 3422, y: 1181, width: 650, height: 32)
let notch = NotchGeometry.frame(screen: screen, visible: visible, topInset: 32, left: left, right: right)
check(notch.maxY == 1181 && notch.height == 44, "tab hugs bottom of notch without entering camera housing")
check(notch.midX == (left.maxX + right.minX) / 2, "tab is centered on notch rather than assuming primary screen origin")
check(screen.contains(notch), "notch tab stays within its secondary display")
let external = CGRect(x: -2560, y: -400, width: 2560, height: 1440)
let externalVisible = CGRect(x: -2560, y: -400, width: 2560, height: 1410)
let plain = NotchGeometry.frame(screen: external, visible: externalVisible, topInset: 0, left: nil, right: nil)
check(plain.midX == external.midX && plain.maxY == externalVisible.maxY - 4, "non-notched screen uses center below menu bar, including negative origins")
let autoHidden = NotchGeometry.frame(screen: screen, visible: screen, topInset: 32, left: left, right: right)
check(autoHidden.maxY == screen.maxY - 32, "auto-hidden menu bar cannot move the tab into the notch")
let narrowScreen = CGRect(x: 0, y: 0, width: 180, height: 500)
let narrow = NotchGeometry.frame(screen: narrowScreen, visible: narrowScreen, topInset: 32, left: nil, right: nil)
check(narrowScreen.contains(narrow), "small display fallback stays on screen")
print("PASS: notch safe area, external-screen fallback, negative origins, auto-hidden menu bar, and narrow displays")
'''
build = root / '.build/notch-test'; build.mkdir(parents=True, exist_ok=True)
source = build / 'main.swift'; source.write_text(fixture)
flags = []
if (root / '.build/overlay.json').exists(): flags = ['-vfsoverlay', str(root / '.build/overlay.json')]
subprocess.run(['xcrun','swiftc','-swift-version','5','-module-cache-path',str(root / '.build/module-cache2'),*flags,str(root / 'Sources/WindowMochi/NotchInteraction.swift'),str(root / 'Sources/WindowMochi/NotchController.swift'),str(source),'-o',str(build/'test')],check=True)
subprocess.run([str(build/'test')],check=True)
