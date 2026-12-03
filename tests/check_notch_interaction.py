"""Exercise hover/menu transitions without moving the real pointer or opening windows."""
from pathlib import Path
import subprocess
root=Path(__file__).resolve().parents[1]
fixture=r'''
import Cocoa
func L(_ key: String, _ args: CVarArg...) -> String { key }
func check(_ condition: Bool, _ message: String) {
    if !condition { print("FAIL: " + message); exit(1) }
}
let screen = CGRect(x: 2000, y: 0, width: 1512, height: 982)
let visible = CGRect(x: 2000, y: 0, width: 1512, height: 950)
let tab = NotchGeometry.frame(screen: screen, visible: visible, topInset: 32, left: nil, right: nil)
let hot = NotchGeometry.activationRegion(tab: tab, screen: screen)
let drawer = NotchGeometry.drawerFrame(tab: tab, visible: visible, desiredHeight: 1000)
check(drawer.height >= 160 && drawer.height <= 560 && drawer.width >= 300, "menu has readable dimensions rather than collapsing to a gray strip")
check(drawer.maxY < tab.minY && visible.contains(drawer), "menu stays below the tab on the same secondary screen")
let away = CGPoint(x: 20, y: 20)
let atNotch = CGPoint(x: hot.midX, y: hot.midY)
let atTab = CGPoint(x: tab.midX, y: tab.midY)
let atMenu = CGPoint(x: drawer.midX, y: drawer.midY)
var state = NotchInteraction()
check(state.mode == .hidden, "idle startup is hidden")
state.update(pointer: away, hotZone: hot, tab: tab, drawer: nil, now: 1)
check(state.mode == .hidden, "unrelated pointer movement cannot show Mochi")
state.update(pointer: atTab, hotZone: hot, tab: tab, drawer: nil, now: 2)
check(state.mode == .hidden, "invisible tab does not form a large activation surface")
state.update(pointer: atNotch, hotZone: hot, tab: tab, drawer: nil, now: 3)
check(state.mode == .revealed, "notch hover reveals Mochi")
state.toggleMenu(now: 3.1, keyboard: false)
check(state.mode == .expanded, "click opens the control panel")
state.update(pointer: away, hotZone: hot, tab: tab, drawer: drawer, now: 3.3)
check(state.mode == .expanded, "crossing the small gap does not close the panel")
state.update(pointer: atMenu, hotZone: hot, tab: tab, drawer: drawer, now: 4)
check(state.mode == .expanded, "panel stays open while interacting with its contents")
state.toggleMenu(now: 4.1, keyboard: false)
check(state.mode == .revealed, "second click closes the menu instead of leaving native tracking stuck")
state.update(pointer: away, hotZone: hot, tab: tab, drawer: nil, now: 5)
check(state.mode == .hidden, "pointer exit retracts the whole companion")
state.toggleMenu(now: 6, keyboard: true)
state.update(pointer: away, hotZone: hot, tab: tab, drawer: drawer, now: 10)
check(state.mode == .expanded, "keyboard shortcut works even with the pointer elsewhere")
state.update(pointer: atMenu, hotZone: hot, tab: tab, drawer: drawer, now: 11)
state.update(pointer: away, hotZone: hot, tab: tab, drawer: drawer, now: 12)
check(state.mode == .expanded, "keyboard-opened controls remain pinned until explicit dismissal")
state.toggleMenu(now: 13, keyboard: true); state.hide()
check(state.mode == .hidden, "Escape and close reset the state")
print("PASS: idle hiding, notch hover, gap grace, readable menu geometry, second-click toggle, keyboard access, and dismissal")
'''
build=root/'.build/notch-interaction-test';build.mkdir(parents=True,exist_ok=True)
source=build/'main.swift';source.write_text(fixture)
flags=[]
if (root/'.build/overlay.json').exists(): flags=['-vfsoverlay',str(root/'.build/overlay.json')]
subprocess.run(['xcrun','swiftc','-swift-version','5','-module-cache-path',str(root/'.build/module-cache2'),*flags,str(root/'Sources/WindowMochi/NotchInteraction.swift'),str(root/'Sources/WindowMochi/NotchController.swift'),str(source),'-o',str(build/'test')],check=True)
subprocess.run([str(build/'test')],check=True)
