# 0014. Measure saved time against the time the key is held

Status: Accepted

## Context

The control head shows how much time dictating saved this week compared with typing the same words. The number only means something if it is computed the same way for every dictation, whichever hotkey started it and whatever happens after the key comes up.

A dictation has two parts. While the key is held, the user speaks. After the release, Roger transcribes and, on the LLM cleanup hotkey, reformats the text. The second part takes noticeably longer on the LLM path. With a Bluetooth headset, the switch to call mode adds a short delay right at the start of a press.

## Decision

Saved time is the typing time for this week's words minus the time spent speaking them: `SavedTime(words:spokenSeconds:typingAt:)`.

- **Speaking time is the time the key was held.** `DictationSession` takes the start timestamp when the press begins, before the state changes and before media is paused or the microphone opens. So the Bluetooth route switch counts as part of the press, because the user is holding the key through it. The duration ends at the release. Transcription and formatting are Roger's time and are not charged to the user. `DictationOutcome.duration` and `DictationRecord.duration` carry this value.
- **Typing time comes from a setting.** `TypingSpeed` is words per minute, 40 by default, clamped to 20–200. The value is clamped rather than rejected because it is read back from `UserDefaults`, where anything may have been written, and zero would divide by zero.
- **The result is clamped at zero.** Someone who speaks slower than they type has not lost time, they have only gained none.
- **No measurement shows as a dash, not `0min`.** A `0min` reads as a measured value, the dash as the absence of one.
- **The tally is per week**, Monday to Sunday regardless of the region's first weekday, and is stored with the history (see 0010). Once the week is over, the readout shows zero until the next dictation starts a new tally.
- **Entries recorded before Roger measured duration** have words but no duration. Their speaking time is estimated at 130 words per minute (`TypingSpeed.spoken`). That week can contain such entries, later weeks cannot.

## Alternatives

### Measure until the text is inserted

That is closer to wall-clock time, but it scores the same sentence differently on the two hotkeys. LLM cleanup takes longer, so the stat would punish the mode that does more work, and a slow model would look like slow speaking.

### Start the clock when the microphone is open

That leaves out the Bluetooth route switch. The user is holding the key through it, so leaving it out would flatter Bluetooth headsets.

### Treat legacy entries as zero speaking time, or drop them

Zero would credit those words with their full typing time and inflate the week. Dropping them would empty the readout for the week the update lands in. The estimate is wrong by a little instead of by a lot, and only for one week.

## Consequences

- Both hotkeys score the same spoken sentence the same way.
- The stat says nothing about how long Roger takes after the release. Recognition or formatting latency has to be measured separately.
- A press that produces no text adds no history record, so it counts neither words nor speaking time.
- Changing the typing speed changes the whole week's readout at once, because the tally stores words and speaking time, not saved minutes.
