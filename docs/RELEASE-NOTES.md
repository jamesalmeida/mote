# Release notes — Mote

Newest first. Bundled with the app for Safe Mode → Build / release notes.

## 2026.11.18.1 — 2026-11-18

- Your day as a timeline: "show me my day" draws the hours with each event as a block in its calendar's colour, overlapping events side by side, all-day ones along the top and a red line at the current time; it opens at now. Anything with a time can be shown this way, like reminders by when they're due

## 2026.11.17.4 — 2026-11-17

- Ask what's on your calendar for a day, a week or a month and Mote answers and shows it: a week as a list by day, a month as a calendar where tapping a day shows what's on it. It appears just for that answer and is gone once you close it, so your layout doesn't change. The answer keeps a button for it in your conversation history: tap it to see it again, with what's on those days now. Any list of your calendar can now cover whatever days you like
- A Microphone setting ("Mote can hear you"): turn it off to stop Mote hearing you without ending a call or conversation. Ask for a mute button and it's a mic you can tap on and off
- On a live call the voice is Mote itself: it talks about what it does in the first person ("I've added…") and never as if someone else did it

## 2026.11.17.3 — 2026-11-17

- Live calls. In Settings, "Voice conversations" can be a live call with OpenAI or Grok instead of the standard way: tap the orb and just talk, like a phone call. The voice answers in under a second and you can talk over it any time. Anything it can't do itself (your screen, settings, calendar, reminders, memory, the web) it hands to Mote on your usual AI model, then tells you the result. Tap the orb to hang up. What's said on a call stays in your conversation history
- Muting works mid-answer, from any of your devices. Muted, Mote finishes what it had already started saying, silently, with its words under the orb, then shows the rest as text. Unmuted, it speaks from the next sentence. An answer that starts muted is text from the start, with no voice made for it
- Layouts can change when the screen is wider than tall: ask for "the top buttons in a column down the side in landscape" and they move as you turn the device, then move back. Parts can also look different, or hide, when wide
- Talk over Mote. Once you tap the orb, the microphone stays open for the whole conversation, even while Mote thinks and speaks. Start talking and it stops to listen; no tap needed. If you spoke too soon or said the wrong thing, just keep talking while it's still thinking: your correction is sent together with what you said before. The conversation ends when you go quiet for a few seconds, or tap the orb when it's listening
- The message field and anything else in the middle of the top or bottom row now line up with the orb on an iPhone Duo in landscape, where the status bar runs down one side
- A long answer under the orb no longer runs behind the message field: it stops above it and scrolls, showing the newest words

## 2026.11.17.2 — 2026-11-17

- Whatever is in the middle of the top or bottom row now sits centred under the orb, even when the corners hold different numbers of buttons
- See what Mote can use. Ask for "a list of your permissions in my settings": calendar, reminders, location, notifications, alarms, microphone, speech recognition, camera and Live Activities, each with a switch. Flipping one that hasn't been asked shows the phone's prompt; anything else opens the Settings app, the only place iOS lets you change it. Mote can also tell you out loud what it is allowed to use
- An on/off setting can be one round icon button instead of a switch: "a single button that mutes and unmutes you" shows a speaker, or a crossed-out speaker when muted, and flips it when tapped. Works for any on/off setting

## 2026.11.17.1 — 2026-11-17

- Mote can build much more. Besides buttons, panels and lists it now has sections, rows and columns of parts, pictures and symbols, progress bars and rings, menus, sliders, steppers, segmented pickers, date and time pickers, and a top bar in any panel. Ask for "a slider for pages read in my settings panel" or "a row of three buttons at the bottom"
- Any list can be shared: "a share button for my reminders" hands them to the share sheet as a text file, like the conversation
- Any button can ask before it acts: "ask me first"
- Lists say what they show and what tapping or swiping a row does, and Mote can change that ("tap a calendar event to ask me about it")
- If you ask for something your installed version can't draw yet, Mote says it needs an app update instead of building something that does nothing
- Your existing screen was converted to the new parts. Undo history from before the update is gone

## 2026.11.15.6 — 2026-11-15

- One Mote on all your devices. Your iPhone and iPad now show the same screen and the same conversation, as well as sharing settings, memories and connections. Add a button on one and it appears on the other; "undo" reverts the last change made on either. Nothing to switch on: both need the same Apple Account with iCloud Keychain on, and each has to open Mote once. Timers, alarms, Live Activities and routines stay with the device they were set on
- When your devices first come together, the screen of the first one to have checked in is kept and the other's parts are added to it where the names don't clash (one "undo" takes them back off). The first one's conversation is the one both show from then on
- See what Mote remembers. Ask "show me what you remember about me" for a list you can open; swipe a memory away to forget it
- Export the conversation. Ask "add an export button to my chat history" for a share button at the top of the history panel. It hands the conversation to the share sheet as a text file, to save, copy or send
- When you ask for something Mote can't do yet, it can pass the request on to the people who build it, and tells you when it has. The request describes the missing ability in Mote's own words and leaves out anything personal

## 2026.11.15.5 — 2026-11-15

- Memory. Mote now keeps lasting facts about you between conversations: "remember that my partner is called Dana", or just mention something lasting and it will say "I'll remember that". Ask "what do you know about me?", "forget that", or "forget everything about me"
- Your iPhone and iPad now share what Mote remembers and your settings (voice, model, name, appearance and the rest). Both need to be signed in to the same iCloud account with iCloud Keychain on; there is nothing to set up. The first device to open this build keeps its settings where the two differ, and memories from both are combined. What's on screen and the conversation still belong to each device
- Location. Ask "where am I?", "what's near me?" or anything that depends on where you are. Mote asks for your location the first time, uses it for that one question, and never follows you
- Routines. "Every weekday at eight, tell me my day" or "at six tonight, read me the score". At that time Mote does the work by itself, with the app closed, and the answer arrives as a notification you can read without opening anything. For your calendar and reminders it quietly wakes the app for a few seconds; if the phone doesn't respond (the app was swiped away, say) the answer says what is missing. Where you are can't be read in the background. If push isn't available on a device, you get a notification to tap instead and Mote answers when you do
- Behind the scenes, a fast second model (Jev) now reads each message alongside the main one. When you have many memories it picks the ones that matter for what you asked
- Fixed the picture of your screen reaching Mote upside down when the device is held sideways (reported from an iPad on build 2026.11.15.4). Mote could still read it, but less reliably, and it showed upside down in chat history
- "Recent events" in Safe Mode now notes the shape of each screen picture as the system delivered it
- Asking Mote to look at your screen after sharing has stopped now brings up the Start Broadcast sheet by itself. Before, Mote went by the earlier conversation, believed it was still sharing, and could see nothing (reported on build 2026.11.15.4)
- When Mote ends the sharing itself, the app now always knows it ended. And if the phone ends a broadcast without telling Mote, Mote notices the next time you ask something and offers to start again

## 2026.11.15.4 — 2026-11-15

- Fixed a crash while sharing your screen: reopening the microphone after the phone's audio setup changed could abort the app (reported from build 2026.11.15.3, tapping the orb after coming back to Mote)
- Fixed Mote going silent after you left the app while sharing: the microphone used to shut off when the audio setup changed and stay off. It now reopens straight away, and both the microphone and the speaker are started while Mote is still on screen and kept running until you stop sharing
- Safe Mode has a "Recent events" list: what Mote heard while you were sharing, whether the picture of your screen arrived, whether it spoke, and any problem. Copy it out if something goes wrong

## 2026.11.15.3 — 2026-11-15

- Camera: the photo button on a text field now offers Take Photo as well as Choose from Library. Ask for "a camera button that sends you a photo" for one that goes straight to the camera
- Screen sharing: Mote can see your screen while you use other apps. Say "look at my screen" (or ask for a share-screen button, or use Safe Mode), tap Start Broadcast, then leave Mote and just talk. Each time you ask something, Mote is shown your screen as it is at that moment and answers out loud. Say "stop looking at my screen", tap the button again, or stop it from the red recording indicator
- While sharing, the microphone stays on and Mote keeps listening without the orb being tapped, so it will also hear a video or a person talking nearby. Headphones help. Nothing from your screen is sent except the one picture that goes with each question

## 2026.11.15.2 — 2026-11-15

- Live Activities. A running timer now shows its countdown on the lock screen and in the Dynamic Island, with Mote closed. Tapping Stop on a ringing timer clears it
- Ask for a Live Activity of your own: "keep my flight to Denver on my lock screen, gate B12, counting down to boarding at 11:15", or "track my reading, I'm at forty percent". Say "the gate changed to D7" to update it and "take the flight off my lock screen" to end it
- Limits worth knowing: a Live Activity lasts eight hours at most, there can be three at once (plus timers), and it only changes when you tell Mote while the app is open

- Calendar and reminders can now be changed, not just read and added to: "move my dentist appointment to 4:30", "rename it to checkup", "delete that", "push the floss reminder to six". For an event that repeats, the change applies to that one day unless you say all of them
- Say which calendar or list: "add it to my work calendar", "put milk on my groceries list". Ask "what calendars do I have?"
- Share to Mote. Mote is now in the share sheet: from Photos, Safari or any app, share a picture, a link or some text, add a note if you like ("when should I leave for this?"), and read the answer right there. It joins the same conversation as the app
- Send pictures in the app. Ask "let me attach photos in my text field" for a photo button beside the field (up to four per message), or "add a button that sends you a photo and asks what it is" for a one-tap button. Mote sees the picture: it can read text in it, say what it is, or act on it
- Pictures you send show as thumbnails in chat history
- Captions: Mote's words now appear under the orb as it says them, a sentence at a time. With speech turned off, the whole answer appears there instead, for long enough to read. "Hide the captions" turns them off
- The keyboard goes away when you send a message, and when you tap an empty part of the screen or the orb. Before, it stayed up and covered things
- The send arrow is easier to hit
- Fixed: if a permission prompt was left unanswered for a while, the request could still go through after Mote had given up on it, so asking again made a duplicate

## 2026.11.15.1 — 2026-11-15

- A natural voice. Replies are spoken by a neural voice instead of the phone's robotic one. Ask "what voices do you have?" and "switch to Cedar" to change it. If Mote can't reach its server, or you pick the built-in voice, the phone's own voice covers
- The orb has one look per state, and says what it's doing underneath: a ring at rest, a ball of dots while listening (it swells with your voice, and shows the words it's hearing), orbiting dots while thinking, a ribbon while speaking (it moves with Mote's voice). Looks fade into each other instead of snapping. "Hide the status text" turns the words off
- "Getting ready" no longer has a look of its own: the listening look fades in while the microphone opens
- The orb says "Speaking" when sound actually starts, not while the voice is still loading
- Web search: ask about the weather, news, scores, prices. Mote says "let me check" and answers in a sentence or two. Works on every model
- Timers and alarms: "set a pasta timer for ten minutes", "wake me at seven". They ring like the Clock app's, even on silent, with Mote closed. iOS asks permission the first time; if you decline, they arrive as notifications instead. A running timer counts down under the orb. Ask "how long is left?" or for a timers panel
- Menus can be drawers: ask for a menu that slides in from the left or right instead of up from the bottom. Tap outside it or push it back to close
- Fixed: words Mote says before doing something ("Let me check.") are spoken right away instead of after the work finishes

## 2026.11.14.3 — 2026-11-14

- Talk to Mote: tap the orb, speak, and it answers out loud, starting at the first sentence instead of waiting for the whole answer. It keeps listening after it answers; stay quiet and it goes idle
- The orb shows a separate "getting ready" look until the microphone is actually open
- Tap while it's listening to send right away, while it's thinking to cancel, while it's speaking to interrupt
- Ask "which models can you use?" and "switch to Grok" (or Claude, GPT, Gemini) to change who answers
- Everything said is remembered across launches
- Ask for things on screen and they appear and stay: "put a menu in the top left that shows our chat history", "add a settings button", "add a text field so I can type"
- Settings exist from the start (AI model, appearance, hands-free, spoken answers, name); ask for a button to see them, or just say "go dark"
- Ask for settings of your own ("add a setting for whether you should be formal") and Mote follows them
- "Undo that" reverts the last request, on screen or in settings
- Safe Mode (long-press the orb): type to Mote and read its reply (works with no microphone and nothing on screen), undo the last change, clear the screen, see which model last answered, how fast, and the last problem
- Chat history labels each reply with the model that wrote it
- Calendar and reminders: "what's on tomorrow?", "add dentist tomorrow at three", "remind me to floss at nine". iOS asks for access the first time. Ask for a calendar or reminders panel to see them on screen; reminders can be ticked off there
- Connections: hold the orb for Safe Mode, then "Connect a service" to add an MCP server by address (and token if it needs one). Mote can then use that service when you ask
- Fixed: a button in a bottom corner no longer covers the text field's send arrow, and the orb moves above the keyboard

## 2026.11.14.2 — 2026-11-14

- Fills the screen natively on iPad and iPhone Duo (was a scaled iPhone app)
- The orb scales with the screen and stays centered
- On a partly folded Duo the orb moves to one side of the fold

## 2026.11.14.1 — 2026-11-14

- First build: a blank canvas and the mote
- Tap the orb to step through its idle, listening, thinking and speaking states
- Long-press the orb for Safe Mode (version, build, release notes)
