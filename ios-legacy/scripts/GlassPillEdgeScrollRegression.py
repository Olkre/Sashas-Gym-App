"""Run production edge-scroll updates with Foundation geometry and a scroll-view double."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
source = (root / 'ios-legacy/SGym/Components/MusclePills/GlassPillBar.swift').read_text()
advance = source[source.index('    func advanceEdgeScrolling('):source.index('    func finishTracking(')]
fixture = '''import Foundation
final class ScrollView {
    var contentOffset = CGPoint(x: 2000, y: 0)
    var contentSize = CGSize(width: 5000, height: 64)
    func setContentOffset(_ point: CGPoint, animated: Bool) { contentOffset = point }
}
struct Indicator { var bounds = CGRect(x: 0, y: 0, width: 80, height: 36) }
final class Track {
    var isTracking = true
    var bounds = CGRect(x: 0, y: 0, width: 402, height: 64)
    var dragViewportPoint = CGPoint(x: 201, y: 32)
    var grabOffset: CGFloat = 0
    var edgeScrollVelocity: CGFloat = 0
    let scrollView = ScrollView()
    let indicator = Indicator()
    func track(at location: CGPoint, velocity: CGFloat) {
        dragViewportPoint = CGPoint(x: location.x - scrollView.contentOffset.x, y: location.y)
    }
ADVANCE
}
func distance(at x: CGFloat, grabOffset: CGFloat = 0) -> CGFloat {
    let track = Track()
    track.dragViewportPoint.x = x
    track.grabOffset = grabOffset
    let initial = track.scrollView.contentOffset.x
    for _ in 0..<60 { track.advanceEdgeScrolling(by: 1.0 / 60) }
    precondition(abs(track.dragViewportPoint.x - x) < 0.001, "Scrolling detached the held finger")
    return track.scrollView.contentOffset.x - initial
}
let gentle = distance(at: 340)
let medium = distance(at: 380)
let deep = distance(at: 420)
let far = distance(at: 470)
precondition(gentle > 0 && gentle < medium && medium < deep && deep < far,
             "Deeper pulls must progressively increase scroll speed")
precondition(deep > medium * 2 && far > 700, "A deep pull still uses the old slow speed cap")
for x: CGFloat in [340, 380, 420, 470] {
    precondition(abs(distance(at: x) + distance(at: 402 - x)) < 0.001,
                 "Left and right edge acceleration must be symmetric")
}
precondition(abs(distance(at: 410, grabOffset: 30) - medium) < 0.001,
             "Holding the side of the badge changed the requested center")
let track = Track()
track.dragViewportPoint.x = 470
track.advanceEdgeScrolling(by: 1.0 / 60)
let firstSpeed = track.edgeScrollVelocity
track.advanceEdgeScrolling(by: 1.0 / 60)
precondition(firstSpeed > 0 && firstSpeed < track.edgeScrollVelocity && track.edgeScrollVelocity < 1200,
             "Acceleration jumped instantly to its maximum")
track.dragViewportPoint.x = 201
let center = track.scrollView.contentOffset.x
for _ in 0..<10 { track.advanceEdgeScrolling(by: 1.0 / 60) }
precondition(track.scrollView.contentOffset.x == center && track.edgeScrollVelocity == 0,
             "Scrolling continued after returning to center")
track.dragViewportPoint.x = 470
track.isTracking = false
track.advanceEdgeScrolling(by: 1.0 / 60)
precondition(track.scrollView.contentOffset.x == center, "Release did not stop scrolling")
track.isTracking = true
track.scrollView.contentOffset.x = 4598
for _ in 0..<120 { track.advanceEdgeScrolling(by: 1.0 / 60) }
precondition(track.scrollView.contentOffset.x == 4598, "Scrolling exceeded the trailing content bound")
track.scrollView.contentOffset.x = 0
track.dragViewportPoint.x = -100
for _ in 0..<120 { track.advanceEdgeScrolling(by: 1.0 / 60) }
precondition(track.scrollView.contentOffset.x == 0, "Scrolling exceeded the leading content bound")
print("PASS: progressive edge speed, both directions, grab offset, eased acceleration, center/release stop and content bounds")
'''.replace('ADVANCE', advance)
with tempfile.TemporaryDirectory(prefix='sgym-chip-edge-') as directory:
    swift = Path(directory) / 'Regression.swift'
    binary = Path(directory) / 'Regression'
    swift.write_text(fixture)
    subprocess.run(['swiftc', str(swift), '-o', str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
