# EDITH / Spidey Voice + conversation v3

A connected call now keeps one chat widget mounted under a privacy curtain.
Temporary permission/keyguard transitions stop recording, hide private data,
and preserve the user's mic preference and chat history. Resume happens only
when the app is foreground, the call is active and voice remains enabled.
On speech initialization, the shared speech_to_text singleton's status/error
callbacks are explicitly rebound to the active widget (its initialize method
otherwise returns early without changing old callbacks). The mic status is
driven by real recognition events, final transcripts trigger chat, and the
mic resumes after speaking. Temporary recognition timeouts retry with
backoff; permission/service errors explain what to do. Muting or ending a call
cancels capture, timers and queued audio; no background recording.

The local intent classifier was trained on original synthetic everyday
utterances in chat_intents.json. It supplements the existing V2 emotion
classifier (human-labelled weights retained). Train with
`node coach-training/train_chat_intents.mjs` then format the generated Dart
weights. The separate test messages are regression cases, not training
examples. The raw train/test classification score is 28/33; the guarded
hybrid passes the 33 regression messages after adding explicit intent guards.
This small corpus is not a universal conversation or speech accuracy score.

Examples: "are you hearing?" checks whether an actual voice transcript was
received. Typed text never claims that audio was heard. Ordinary greetings,
presence/name questions, thanks, casual chat, boredom, jokes, and local
time/date are supported. Clear general public questions use the existing
confirmation and source-backed research flow; private questions remain
local. Unclear requests get a short clarification, not a repetitive task
command manual. Existing task/project changes still require confirmation.
No external AI API or new paid service is used.

Version 1.7.0-dev.5. Physical microphone behavior and speech recognition depend
on the installed OS speech service and microphone permission. Automated tests
simulate permission transitions and actual platform speech events, not a
physical microphone.
