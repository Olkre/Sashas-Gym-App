"""Replay SSE over HTTP through the app's actual stream-consumption loop.
Run: python3 ios-legacy/scripts/CoachStreamRegression.py
"""
from pathlib import Path
import http.server
import json
import subprocess
import tempfile
import threading

root = Path(__file__).resolve().parents[1]
view = (root / 'SGym/Other/App/Views/CoachChatView.swift').read_text()
start = view.index('        var parser = CoachEventStreamParser()')
loop = view[start:view.index('        guard let completion else', start)]
parser = (root / 'SGym/Other/App/Views/CoachEventStreamParser.swift').read_text()
frames = [
    ('activity', {'type': 'response_start'}),
    ('chunk', {'content': 'Hello 🏋️\n'}),
    ('chunk', {'content': 'Coach'}),
    ('done', {'traces': [], 'usage': {'input': 12, 'output': 3}, 'followUps': []}),
]
fixtures = []
for newline in ['\n', '\r\n', '\r']:
    stream = ': heartbeat' + newline * 2
    for event, payload in frames:
        stream += f'event: {event}{newline}data: {json.dumps(payload, ensure_ascii=False)}{newline}{newline}'
    fixtures.append(stream.encode())
fixtures.append(fixtures[0].rstrip(b'\n'))  # Preserve the existing EOF flush behavior.
fixtures.append(b'\xef\xbb\xbf' + fixtures[0])
fixtures.append(b'event: chunk\ndata: {"content":\ndata: "Hello \\ud83c\\udfcb\\ufe0f\\nCoach"}\n\nevent: done\ndata: {}\n\n')

class Handler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200)
        self.send_header('Content-Type', 'text/event-stream; charset=utf-8')
        self.end_headers()
        self.wfile.write(fixtures[int(self.path[1:])])

    def log_message(self, *args):
        pass

server = http.server.HTTPServer(('127.0.0.1', 0), Handler)
threading.Thread(target=server.serve_forever, daemon=True).start()
program = parser + '''
struct CoachStreamCompletion {}
var receivedText = ""
var eventNames: [String] = []
func logCoachStreamEvent(_ event: String, payloadBytes: Int, count: Int) {}
func consumeCoachStreamEvent(_ event: String, data: String, assistantID: UUID) throws -> CoachStreamCompletion? {
    let json = try JSONSerialization.jsonObject(with: Data(data.utf8)) as! [String: Any]
    eventNames.append(event)
    if event == "chunk" { receivedText += json["content"] as! String }
    return event == "done" ? CoachStreamCompletion() : nil
}
for fixture in 0..<FIXTURE_COUNT {
    receivedText = ""
    eventNames = []
    let assistantID = UUID()
    let (bytes, _) = try await URLSession.shared.bytes(from: URL(string: "http://127.0.0.1:PORT/\\(fixture)")!)
LOOP
    precondition(completion != nil, "Missing done event")
    precondition(receivedText == "Hello 🏋️\\nCoach", "Lost or corrupted chunks")
    precondition(eventNames.last == "done", "Wrong event framing")
    precondition(eventNames.count == (fixture == 5 ? 2 : 4), "Merged events")
}
print("Coach stream regression passed (6 HTTP fixtures).")
'''.replace('FIXTURE_COUNT', str(len(fixtures))).replace('PORT', str(server.server_port)).replace('LOOP', loop)
try:
    with tempfile.TemporaryDirectory(prefix='coach-stream-regression-') as directory:
        path = Path(directory) / 'main.swift'
        path.write_text(program)
        subprocess.run(['swift', str(path)], check=True)
finally:
    server.shutdown()
