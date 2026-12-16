#!/bin/sh
# Checks telling voices apart (meetlint-listen --voices) end to end, with meetings made of macOS's Japanese voices:
#   1. two people talk; naming them remembers both in voices.json, and the names go into the transcript; a line given
#      to the other voice (as in Meetlint) goes into the transcript as a voiceFix record;
#   2. a later meeting with the same two recognizes them from the start (known voice), and adds to what is remembered;
#   3. a meeting with two other people leaves what is remembered as it was (a wrong recognition must not add to it);
#   4. a voice recognized as someone, given another name, was someone else: who it was taken for is left as remembered;
#   5. two voices whose names are swapped keep who they are remembered as, under the other's name.
# Synthetic voices are far more alike than people, so this checks the plumbing, not how well it tells real people apart.
# Run by `make test-voices`. Uses a temporary MEETLINT_DIR: your own voices.json is not touched. Needs the voice models
# (downloaded on the first run, about 20 MB).
set -e
cd "$(dirname "$0")/.."
LISTEN=${MEETLINT_LISTEN:-build/meetlint-listen}
[ -x "$LISTEN" ] || { echo "No $LISTEN: run make build first" >&2; exit 2; }
WORK=$(mktemp -d)
trap '[ -n "$KEEP" ] && echo "kept: $WORK" || rm -rf "$WORK"' EXIT   # KEEP=1 keeps the meetings, to look into a failure
export MEETLINT_DIR="$WORK/dir"
mkdir -p "$MEETLINT_DIR"
failures=0
check() { if eval "$2"; then echo "ok: $1"; else echo "FAILED: $1"; failures=$((failures + 1)); fi; }

# A small tool that joins audio files, with a second of silence after each.
cat > "$WORK/join.swift" <<'SWIFT'
import AVFoundation
let arguments = Array(CommandLine.arguments.dropFirst())
let first = try AVAudioFile(forReading: URL(fileURLWithPath: arguments[1]))
let format = first.processingFormat
let out = try AVAudioFile(forWriting: URL(fileURLWithPath: arguments[0]), settings: format.settings)
let silence = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(format.sampleRate))!
silence.frameLength = silence.frameCapacity
for path in arguments.dropFirst() {
    let file = try AVAudioFile(forReading: URL(fileURLWithPath: path))
    let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
    try file.read(into: buffer)
    try out.write(from: buffer)
    try out.write(from: silence)
}
SWIFT
swiftc -O "$WORK/join.swift" -o "$WORK/join" 2>/dev/null

say_to() { say -v "$1" -o "$WORK/$2.aiff" "$3"; }
say_to Kyoko k1 "決済のウェブフックが失敗したときのリトライについて確認させてください。今は何回まで再送していますか。"
say_to Kyoko k2 "なるほど、それなら上限を超えたときに運用へ通知が飛ぶようにしたいですね。"
say_to Kyoko k3 "了解です、では次のスプリントで対応しましょう。チケットは私が切っておきます。"
say_to Kyoko k4 "あと、管理画面の検索が遅いという問い合わせも来ているので、そちらも見てもらえますか。"
say_to Grandpa g1 "今は指数バックオフで最大五回、間隔は最初が一分で、そこから倍々に伸びていく実装になっています。"
say_to Grandpa g2 "アラートはまだ無いはずなので、追加が必要だと思います。監視の設定も合わせて見直しましょう。"
say_to Grandpa g3 "分かりました、レビューは私の方でやります。来週の水曜日までには終わらせます。"
say_to Grandpa g4 "検索はインデックスが効いていない可能性があるので、実行計画を確認してみます。"
say_to Flo f1 "来月のリリース日程について共有します。二十日を予定していますが、問題ないでしょうか。"
say_to Reed r1 "大丈夫です。それまでにテスト環境での確認を終わらせておきます。"
cd "$WORK"
./join m1.caf k1.aiff g1.aiff k2.aiff g2.aiff k3.aiff g3.aiff
./join m2.caf g4.aiff k4.aiff g2.aiff k2.aiff
./join m3.caf f1.aiff r1.aiff f1.aiff r1.aiff
# Long enough to name them while it runs: both are recognized in the first half.
./join m4.caf g4.aiff k4.aiff g2.aiff k2.aiff g1.aiff k1.aiff g3.aiff k3.aiff g4.aiff k4.aiff
cp m4.caf m5.caf
cd - >/dev/null

listen() { "$LISTEN" --voices --locale ja-JP --input "$WORK/$1.caf" --out "$WORK/$1.jsonl"; }
people() { python3 -c 'import json, sys; print(" ".join(sorted("%s:%d" % (p["name"], p["count"]) for p in json.load(open(sys.argv[1]))["people"])))' "$MEETLINT_DIR/voices.json"; }

echo "Meeting 1: two people, named while it runs"
listen m1 > "$WORK/m1.log" 2>&1 &
pid=$!
# Name them as soon as both have a number, as the user would in Meetlint.
for _ in $(seq 1 240); do grep -q 'voice 2\]' "$WORK/m1.log" && break; sleep 0.25; done
echo '{"1": "京子", "2": "源蔵"}' > "$MEETLINT_DIR/voice-names.json"
# And give voice 1's first line to voice 2, as the user would from its menu.
fixed=$(sed -n 's/^\[others \([0-9.]*-[0-9.]*\) .* voice 1\].*/\1/p' "$WORK/m1.log" | head -1)
echo "{\"$fixed\": 2}" > "$MEETLINT_DIR/voice-fixes.json"
wait $pid
check "both voices numbered" "grep -q 'voice 1\]' '$WORK/m1.log' && grep -q 'voice 2\]' '$WORK/m1.log'"
check "the names are printed" "grep -q '^Voice 1 is 京子 (named)' '$WORK/m1.log' && grep -q '^Voice 2 is 源蔵 (named)' '$WORK/m1.log'"
check "the names are in the transcript" "grep -q '\"type\":\"voiceName\"' '$WORK/m1.jsonl'"
check "the line given to voice 2 is in the log and the transcript" "grep -q '^Line $fixed is voice 2 (源蔵)' '$WORK/m1.log' && grep -q '\"type\":\"voiceFix\"' '$WORK/m1.jsonl'"
check "both are remembered" "[ -f '$MEETLINT_DIR/voices.json' ] && people | grep -q 京子 && people | grep -q 源蔵"
check "voices.json is for this user only" "[ \"\$(stat -f %Lp '$MEETLINT_DIR/voices.json')\" = 600 ]"
before=$(people)

echo "Meeting 2: the same two people"
listen m2 > "$WORK/m2.log" 2>&1
check "recognized from the start" "grep -q '^Voice [0-9]* is 京子 (known voice)' '$WORK/m2.log' && grep -q '^Voice [0-9]* is 源蔵 (known voice)' '$WORK/m2.log'"
check "what they said is added to what is remembered" "[ \"\$(people)\" != '$before' ]"
cp "$MEETLINT_DIR/voices.json" "$WORK/after-m2.json"

echo "Meeting 3: two other people"
listen m3 > "$WORK/m3.log" 2>&1
check "what is remembered is unchanged" "cmp -s '$MEETLINT_DIR/voices.json' '$WORK/after-m2.json'"
wrong=$(grep -c '(known voice)' "$WORK/m3.log" || true)
[ "$wrong" -eq 0 ] || echo "note: $wrong of the other people taken for someone remembered (synthetic voices are alike; see MEETLINT_KNOWN_VOICE_THRESHOLD)"

# id name sha1-of-embedding, one person a line
ids() { python3 -c 'import json, sys, hashlib; [print(p["id"], p["name"], hashlib.sha1(json.dumps(p["embedding"]).encode()).hexdigest()) for p in json.load(open(sys.argv[1]))["people"]]' "$1"; }
# Waits for both to be recognized in a meeting started in the background, then writes voice-names.json ($1: a python
# expression of k and g, their voice numbers).
when_known() {
    for _ in $(seq 1 240); do grep -q '(known voice)' "$WORK/$2.log" && [ "$(grep -c '(known voice)' "$WORK/$2.log")" -ge 2 ] && break; sleep 0.25; done
    k=$(sed -n 's/^Voice \([0-9]*\) is 京子 (known voice)/\1/p' "$WORK/$2.log" | head -1)
    g=$(sed -n 's/^Voice \([0-9]*\) is 源蔵 (known voice)/\1/p' "$WORK/$2.log" | head -1)
    python3 -c "import json, sys; k, g = int(sys.argv[1]), int(sys.argv[2]); print(json.dumps($1))" "$k" "$g" > "$MEETLINT_DIR/voice-names.json"
}

echo "Meeting 4: the same two; 京子's voice named 新人"
ids "$MEETLINT_DIR/voices.json" > "$WORK/before-m4"
listen m4 > "$WORK/m4.log" 2>&1 &
pid=$!
when_known '{str(k): "新人", str(g): "源蔵"}' m4
wait $pid
ids "$MEETLINT_DIR/voices.json" > "$WORK/after-m4"
kid=$(awk '$2 == "京子" { print $1 }' "$WORK/before-m4")
check "京子 is remembered as before" "grep -q \"\$(grep \"^$kid \" '$WORK/before-m4')\" '$WORK/after-m4'"
check "新人 is remembered, as someone new" "awk '\$2 == \"新人\"' '$WORK/after-m4' | grep -qv '^$kid '"

echo "Meeting 5: the same two; their names swapped"
python3 - "$MEETLINT_DIR/voices.json" <<'PY'   # 新人 was 京子 all along: leave the two who were there before
import json, sys
d = json.load(open(sys.argv[1])); d["people"] = [p for p in d["people"] if p["name"] != "新人"]; json.dump(d, open(sys.argv[1], "w"))
PY
ids "$MEETLINT_DIR/voices.json" > "$WORK/before-m5"
listen m5 > "$WORK/m5.log" 2>&1 &
pid=$!
when_known '{str(k): "源蔵", str(g): "京子", "renamed": [k, g]}' m5
wait $pid
ids "$MEETLINT_DIR/voices.json" > "$WORK/after-m5"
gid=$(awk '$2 == "源蔵" { print $1 }' "$WORK/before-m5")
check "who was 京子 is now 源蔵, and the other way round" "grep -q \"^$kid 源蔵 \" '$WORK/after-m5' && grep -q \"^$gid 京子 \" '$WORK/after-m5'"
check "no one else is remembered" "[ \"\$(wc -l < '$WORK/after-m5' | tr -d ' ')\" = 2 ]"

if [ "$failures" -gt 0 ]; then echo "$failures failed"; exit 1; fi
echo "All passed"
