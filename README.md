# InkVoice

<img src="Resources/Design/InkVoice.svg" alt="InkVoice speaking quill" width="96" />

InkVoice is a local English dictation prototype for Apple Silicon Macs.

Use the menu-bar quill to start dictation and insert text into an editor.
Parakeet TDT 0.6B v2 (Q8) runs on the device for both English previews and
final text. Silero detects speech. Text inserted into an app is subject
to that app’s own data handling. Some editors use the clipboard temporarily.
This is an early release. Check the text before sending it.

## Install from a disk image

On Apple Silicon with macOS 27.3 or later, open the DMG and drag InkVoice
to Applications. Eject the image, then open the installed copy. Both speech
models and the runtime are included. No developer tools or downloads are
needed to dictate. See Install.txt on the image for first-launch guidance.
The test build is ad hoc signed and has no Apple notarization. Follow local
device policy if macOS blocks launch. Updates can require fresh permissions.

Allow the microphone, then choose which apps InkVoice can control. Start
with TextEdit. The quill menu's **Permissions…** reopens setup at any time.

## Updates

Release builds include Sparkle. **Check for Updates…** contacts GitHub on
demand. Automatic checks and installation start off. Enable checks first
if you want automatic installation. Turning checks off also turns off
automatic downloads. Disable both to keep checks manual. The update service
sees normal network metadata such as your IP address and app version.
System profiling is disabled. InkVoice sends no audio, transcripts or
dictionary entries to the update service.

The updater requires a signed feed for this app and checks the archive
signature before extraction. It defers checks and declines relaunch during
dictation or while text needs recovery. Save pending text before installing.
Updates use full images and may require renewed macOS permissions.
To update now, finish dictating and save any unsent text. Choose **Check for Updates…**
from the quill menu, install the update and let InkVoice relaunch. Check the version
in the menu footer, then use **Permissions…** and try a short phrase in TextEdit.
The updater uses the public key in the app. You only need the signing key when
publishing a release.

Source installs and standalone builds made with `package.sh` omit Sparkle.
If **Check for Updates…** is missing, quit InkVoice and replace it in
Applications with the copy from the latest release disk image.

## Install or update from source

Use Apple Silicon and macOS 27.3 or later. For repeat builds configure a
[signing identity](#keep-permissions-across-development-builds). A first
installation also works with ad hoc signing.

```sh
sh Scripts/check-machine.sh
sh Scripts/install.sh
```

The installer checks the toolchain and Homebrew, installs the speech runtime
if missing, and verifies both models (about 660 MB on first download).
It builds and signs a release before asking the current app to quit.
Save pending dictation first. Updates check the existing signing requirement
and leave macOS permission settings alone. The first migration uses the
signed development copy in `.local` as its baseline. If the build fails,
see `.local/install.log`.

The app opens from `/Applications` or `~/Applications` when needed. Use
**Permissions…** to check access. Use **Open at Login** to change startup.
The menu reads macOS Login Items each time it opens. A dash means approval is pending.
The menu shows the version and build date. An orange warning beside the
idle quill indicates Secure Keyboard Entry, which can block shortcuts.
The menu identifies the responsible app when available. Run `sh Scripts/check-machine.sh --live`
to sample CPU and memory for 30 seconds.

## Build and test

Tested with Swift 6.4.4 and macOS 27.3 on Apple Silicon. Requires Homebrew
`whisper.cpp` (tested with 1.9.6 including libparakeet and ggml 1.3.0 under
`/opt/homebrew`), Python 3 and the macOS command line tools. The release targets macOS 27.3.

```sh
brew install whisper.cpp
python3 -I Scripts/models.py parakeet vad
sh Tools/test.sh
sh Scripts/package.sh --check
# Optional offline test image and SHA-256 file in .local/releases/
sh Scripts/package.sh --dmg
python3 -B Tools/compare.py --generate parakeet
.build/debug/inkvoice-eval --replay
app=/Applications/InkVoice.app
[ -d "$app" ] || app="$HOME/Applications/InkVoice.app"
open -n -W --stdout "$PWD/.build/demo.log" "$app" --args --demo "$PWD/.local/comparison/everyday.wav"
cat .build/demo.log
```

`sh Tools/test.sh` builds the app and developer tools, then runs the unit tests.
The benchmark and replay executables live in `Tools/Bench` and `Tools/Eval`.
`sh Scripts/package.sh` builds only the app and its dependencies.

Packaging renders the editable SVG artwork with AppKit and uses
Python to build the app icon. Run it in a normal macOS user session.
The comparison, replay and demo use synthetic speech. The demo displays the
floating preview and exits without opening the microphone or inserting text.
Use `open` to run the demo with the installed app’s permissions. The signed
release includes both models, speech libraries, CPU and Metal backends and
the [MIT license](LICENSE) and [third-party notices](NOTICE.md).
Run the test suite in a logged-in macOS session with access to the pasteboard
service. Clipboard tests use isolated, uniquely named pasteboards.

### Keep permissions across development builds

The DMG always uses ad hoc signing and leaves the installed app untouched.
Development installs use ad hoc signing when no identity file exists. With this signing method,
[macOS identifies each changed build separately](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements).
An older entry can still appear in Settings while the running build reports
no access. Use **InkVoice → Permissions… → Check ChatGPT… → Show InkVoice in Finder** to
locate the running copy. Check access again after authorizing that copy.

Run `sh Scripts/package.sh --check` to build and verify without installing.
The script stops if the candidate fails the installed app's signing requirement.
It also skips identical copies. Before deliberately changing identity, save
unsent text and quit InkVoice. Use `sh Scripts/package.sh --change-identity`
only when ready to review permissions again.

For regular development, use a consistent code-signing identity on each Mac.
For an Apple Development identity, use [Xcode's certificate manager](https://developer.apple.com/documentation/xcode/sharing-your-teams-signing-certificates)
under **Settings → Accounts → your team → Manage Certificates** to create
an Apple Development certificate. From `security find-identity -v -p codesigning`, put the chosen
certificate's 40-character hexadecimal fingerprint alone in the ignored
`.local/signing-identity` file. Keep the private key in Keychain. A missing
or invalid configured certificate stops packaging. Switching from ad hoc
to certificate signing is itself an identity change. On macOS 27.3, TextEdit
dictation retained access after reinstalling with a different build number
and the same local self-signed certificate. Verify access on each Mac.

Run `sh Scripts/package.sh --check-signing` to sign two staged versions with
different build numbers and verify the second against the first. It leaves
the installed app untouched. Expect a mismatch with ad hoc signing. A pass
checks the code identity only. Confirm permissions in the running app.

## Try a short dictation

Open InkVoice in Applications. Choose **InkVoice → Permissions… → Check TextEdit…**
or **InkVoice → Permissions… → Check ChatGPT…** for the desktop app. These checks report
the current permission. Individual editors may still reject insertion.
On macOS 27.3, use **System Settings → Privacy & Security → System & App Protection Override**.
Select InkVoice (add it with **+** if necessary), then choose the target apps.
For ongoing access to a specific app, select **At Any Time** beside it
and click **Done**. For **Ask First**, use **Request Temporary Access**
in InkVoice's access dialog. Recheck permissions after rebuilding the locally
signed app. See [Apple's permission guide](https://support.apple.com/en-us/149699).
Microphone permission is for InkVoice itself. An ad hoc rebuild can change
the app's signing identity and cause macOS to ask again.
A copy that was running before you restored access can keep reporting
**Post events: off** (I08). Choose **Reopen InkVoice** when offered, or quit and reopen it.
If needed, **Show InkVoice in Finder** reveals the app in its installation folder.
Shortcut monitors start automatically once access is granted. After setup,
InkVoice checks for microphone and TextEdit or full app access for up to ten minutes
and confirms readiness while idle. Per-app grants remain available. Open a blank TextEdit document and
choose Start dictation. Grant Microphone access on first use and refocus the document.
By default, a standalone Right Command tap starts dictation. The lavender menu-bar quill sits on a transparent background. During capture it turns white on a red tile that pulses unless Reduce Motion is enabled.
Pause for two seconds to insert and keep listening. Double-tap to finish.
A noise segment that produces no words leaves the microphone on. If a
preview disappears during final recognition, InkVoice keeps it for recovery.
Sixty seconds of inactivity ends the session. The prototype reads numeric
`PauseSeconds` and `TimeoutSeconds` defaults in `local.inkvoice.prototype`.

After about 45 seconds in one segment, a half-second pause is enough to
finalize it. At about two minutes the app splits even continuous speech and
keeps listening. Check text near those boundaries during long dictations.

If macOS reports a change of input device or format, InkVoice tries to
reconnect and convert the new input to 16 kHz. A switch may briefly interrupt
capture. If reconnection fails, check the selected input and restart dictation.

### Preview and sounds

The borderless charcoal preview shows a lavender microphone while waiting.
It turns light blue and shows **Transcribing…** as soon as speech is detected,
even before the first words appear. After 160 ms of silence the icon returns
to lavender. This brief delay smooths gaps between syllables and leaves the
insertion timer unchanged.

During **Finalizing…** the microphone stays lavender and continues to pulse
while listening unless Reduce Motion is on. You can start the next phrase
immediately. When InkVoice detects it, the microphone turns light blue and
**Transcribing…** returns, even if the previous phrase is still being inserted.
If you stop dictation, the microphone stays steady lavender until the panel closes.
The preview keeps the phrase visible until delivery or the start of a new
phrase. Sending and recovery messages take priority.

By default (**InkVoice → Panel Follows Text Cursor**) the preview opens just above the
text caret, or below it when there is no room above. If the app does not report a caret,
InkVoice uses the focused text field when it is a single box, and otherwise the remembered
position. The position is read once, when the preview opens; it does not follow the
caret afterwards.

Drag the floating preview by its background. Dragging keeps it in place for
that dictation and InkVoice remembers the position on the active display
for apps that report no caret. Click **Insert now** to finish the current phrase and
keep listening. Double-click to finish and stop. A compact, borderless **Sending…** panel
replaces the controls while a Return request is pending.
**Copy** is enabled when text appears.
Copying live text replaces the clipboard and leaves dictation running.
Escape or **×** stops capture and discards pending text without a prompt.
Text already inserted stays in the editor.

**InkVoice → Sounds** controls three locally generated cues. Wait for the
rising start sound before speaking. A quieter cue follows insertion unless
speech has resumed or a send is pending. A falling cue means InkVoice posted
Return. It cannot confirm delivery by the receiving app. Sounds are on by
default. To avoid transcribing a cue, InkVoice briefly silences incoming
audio during playback and for 150 ms afterward. Turn sounds off if you
prefer to speak immediately.

### Insertion and recovery

InkVoice inserts each finished phrase at the **current caret**. You can
move the caret, switch to another editable field or change apps while
speaking. Highlight text before or during dictation to replace it. The
selection in the focused editor when the phrase is ready is the one that
gets replaced. This also applies if an app moves focus automatically.
Phrases containing typed or pasted text stay tied to their original field.
If focus changes, InkVoice keeps those phrases for recovery.

The speech model capitalizes every phrase as if it began a sentence, so
InkVoice matches the capital to the text around the caret. A phrase keeps
its capital at the start of a field or line, after a list marker, and
after `.`, `?` or `!`. Anywhere else its first letter is lowercased,
except for “I”, acronyms, mixed-case words, dictionary terms and names
that macOS only recognizes with a capital. When the text continues in
lowercase after the caret, the phrase's final period is dropped. In
editors that hide their text, the end of the previous phrase stands in for
the text before the caret. Turn this off with **Match Capitals to
Sentence** in the menu.

InkVoice checks the destination again just before writing. If the field
or range changes during that last check, the phrase stays available to
copy. Web editors can omit the caret or selected text. In that case the
editor determines where the paste lands.

If the field loses focus and no compatible editor is active, InkVoice
holds completed phrases in memory. While listening, it inserts them in
order at the next editable caret or selection. After recording ends, held
text waits for the last field with an empty selection and a readable caret.
Click **×** or copy the held text to cancel automatic insertion. Starting
a new recording in another field keeps older unsent text separate.
If no compatible field was available at speech onset or delivery and
there is no previous field, use **Copy unsent text**.

Sleep, screen lock and switching users stop capture and cancel automatic
delivery when InkVoice receives the notification. A five-second gap in audio
input also stops capture. Silence with a working microphone uses the normal
inactivity timeout.

TextEdit uses direct Accessibility insertion. InkVoice checks the current
caret and surrounding text separately for each queued phrase.

ChatGPT, Codex and supported web editors use a temporary local clipboard
and Command-V directed to the focused editor’s process. This needs permission to
post events. Experimental targets include Chrome and its installed sites,
Edge, VS Code, Slack and Claude Desktop. Other editors can use paste if
they explicitly report an editable field but lack direct insertion.
Secure input or an unverifiable cursor can prevent insertion.

InkVoice checks the cursor or length change and, when available, compares
the inserted range with the intended phrase. It restores the previous
clipboard unless you copied something else. Pasting alone never submits text.
InkVoice waits up to four seconds for a slow editor to confirm the paste.
In chat and web editors, it can also check whether the phrase appears in
the draft. If the paste is unconfirmed, InkVoice blocks sending and keeps
the text for recovery. Check the editor before pasting manually because
the original paste may still arrive. No transcript log is created.
Choose **Copy** to copy pending text and close the warning. InkVoice asks
before quitting with unsent text and never retries a failed insertion.
**Copy last dictation** copies the latest session with successful insertions.
This text stays in memory until the next session inserts text or InkVoice quits.
Use short phrases during testing. Extended uninterrupted speech and paste
in other editors remain unverified.

### Editors that hide their text

Some web editors never report their contents. InkVoice can't confirm a paste
there, so it assumes delivery after posting Command-V. Check the draft before
sending. The first paste waits about four seconds before the next phrase or
**Enter sends** can continue. Later pastes in the same app wait about one second
until InkVoice or that app restarts.

VS Code hides its text when `editor.accessibilitySupport` is `off`. To let
InkVoice confirm pastes there, turn the setting on in one of these ways:

- **Command Palette:** press Shift-Command-P, type `screen reader` and choose
  **Toggle Screen Reader Accessibility Mode**. The shortcut is Shift-Option-F1.
  Run it again to turn the mode off.
- **Settings:** press Command-comma, search for `editor.accessibilitySupport`
  and set **Editor: Accessibility Support** to **on**.
- **settings.json:** add `"editor.accessibilitySupport": "on"`.

Then run **Developer: Reload Window** from the Command Palette. Chat boxes that are
already open can keep hiding their text until the window reloads. After that, InkVoice
can check each paste, and **Enter sends** no longer needs the fixed wait.

With **auto**, the default, VS Code shares the text only while it detects assistive
technology. It may ask whether to enable screen reader mode. **Yes** sets **on**
and **No** sets **off**. Choose **on** for a predictable result.

The Command Palette finds the command, not the setting name. The setting applies
to every VS Code editor and optimizes them for screen readers, which can change
sounds and editor behavior. Set it back to its previous value if you don't want that.

## Keyboard controls

In **InkVoice → Shortcut keys**, choose one or more of Right Command, Left Control,
Left Option and Right Option. Enable a second key before deselecting the
last one. To use both Option keys, select each and then deselect Right Command.
Preferences are local. InkVoice leaves system key mappings alone.
Tap a selected key by itself within one second. Modifier combinations,
clicks while holding a key and long holds do not toggle dictation.

**Tap to insert, double-tap to stop** defaults to on. Turn it off to use a single tap to stop. While listening, one tap
immediately finalizes the current phrase and leaves the microphone on.
Use any enabled shortcut or **Insert now** twice within 0.6 seconds to
stop. You can mix a tap and a click in either order. While paused, a tap
or click checks immediately for an editable field. **InkVoice → Stop dictation**
still ends capture. Escape cancels the recording and discards pending
phrases, including any recognition results still in progress.

**Typing and pasting during a phrase.** While a spoken phrase is pending
and its original editable field is focused, type or press **⌘V** to add
plain text to the preview in light turquoise. Keep speaking to add words
after it. For example, say “one two”, paste “three”, then say “four”.
The editor receives “one two three four” in one insertion. Text copied from
a rich text editor can also offer an RTFD package. When it contains only
the text document, InkVoice inserts the plain text, preserving line breaks
and spaces after typed punctuation.

Backspace removes the last character. Each edit restarts the phrase pause.
Tap to insert early or use Escape to discard. The dictionary applies only
to speech. If the field changes, the mixed phrase goes to recovery.

Images, files, and clipboard items marked concealed or transient go straight
to the editor. To put an inline image after pending speech, click **Insert
now**, wait for the words to appear, then press **⌘V**. Listening continues.
Use **Edit → Paste** in the editor to keep rich formatting.

This requires the keyboard tap and an accessible, non-secure field.
With no pending phrase, typing and pasting work as usual. Other shortcuts,
including modified paste shortcuts, pass through. Use the editor for dead
keys and input methods that need composition.

**Enter sends** is opt-in. Turn it on or off from its submenu, even while
listening. Plain Return or keypad Enter finishes dictation and posts Return
in ChatGPT, Codex, Claude, Gemini desktop, the supported Gemini Chrome app,
VS Code and VS Code Insiders. This includes the whole application.
**Return can submit an existing draft or execute a command in an integrated
terminal, even if you dictated nothing.** Modified Return keeps its normal
behavior. When a send is pending, typing or clicking does not cancel it.
Use Escape to cancel a pending send.

In regular Chrome tabs, InkVoice also handles plain Return in an editable
field on `https://gemini.google.com`. It checks the focused web document
locally using Accessibility. If Chrome does not expose the site or editor
at keypress, Return passes through normally and may submit a partial draft.
After intercepting Return, InkVoice stops listening and waits up to two
seconds for the final phrase to appear in the same editor. If it cannot
verify the insertion or the Gemini editor loses focus, it skips sending.
Other Chrome sites retain their usual keyboard behavior.

In the supported desktop apps, InkVoice waits up to two seconds if a readable
draft has yet to show the insertion. Once observed, the insertion stays
confirmed through hand edits, including undo. An empty or unreadable draft
gets a 100 ms delay, even after clearing text. The original process must
still be frontmost. The last insertion must be in the field where Return
was requested, and that field must still have focus.
With no insertion, Return goes to the same frontmost process after 100 ms
without a field check. Starting another recording cancels the pending send.
Unsent text, errors and interruptions block sending.

### Diagnosing Return

In the separate range check used by the tests,
Return accepts a draft length up to two UTF-16 units above or below the expected length in every supported editor.
**Enter sends** uses the reported draft and focus, so moving the caret
alone does not block Return.

The first three characters of each warning identify the failed check.
Report just that code. R covers Return, I insertion and clipboard, A audio
and recognition, and K keyboard controls. See the [code list](Sources/InkVoiceApp/DebugLog.swift).
R09 means the readable draft did not show the expected insertion in time.

Enable **Developer → Debug log** before reproducing a problem. The ladybug
indicates logging. **Show log…** shows recent events from this launch and
**Show log in Finder** reveals the owner-only file at
`~/Library/Logs/InkVoice/debug.log`. Timestamps cover startup, model readiness,
listening and the first audio buffer. Each numbered speech segment records
speech detection, completion of the focus check, the first preview request, the start of preview decoding,
the first nonempty preview and final decoding (queued, started and completed).
A short phrase can go straight to final decoding. The log also includes insertion
and paste confirmation, clipboard restoration outcomes and Return checks.
For ⌘V during a pending phrase, events beginning with `inlinePaste` indicate
whether InkVoice accepted text, left the paste to the editor, or encountered
a clipboard, timing or focus issue. The log omits dictated text, app names,
audio and clipboard contents.

Logging starts off at launch, starts a fresh file when enabled and switches
off after five hours. The file is capped at about 256 KB. InkVoice clears it
after 24 hours off while running, or at the next launch if that time has
already passed.
`returnPosted` means the key was posted, not that the app delivered a message.

## Personal dictionary

In the **InkVoice** menu, choose **Personal dictionary → Add word…**. Enter the spelling
you want and, optionally, the phrase InkVoice keeps writing. For example, enter
`Moonspire` and `moon spire`. Add another mishearing under the same spelling
to extend the entry. The optional field uses trimmed clipboard text of up to four words and
40 characters. Concealed and transient items are skipped. Review the
suggestion before saving. Conflicting phrases appear by name in the menu.

Before dictionary correction, English dictation replaces unexpected non-Latin
words with corresponding words from the same segment’s latest preview.
Words with no matching Latin reading are dropped, including intentional
non-Latin names. The dictionary then corrects previews and final text.
Matching ignores capitalization and favors the longest whole phrase. Spaces
and hyphens can separate words. A phrase cannot cross a comma or line break.
If multiple entries claim a phrase, it stays unchanged. Check the menu for
conflicts and review common-word warnings before accepting an addition.

Choose **Personal dictionary → Remove filler words…** to drop “uh”, “um”, “erm”,
“hmm” and their longer spellings from dictation, along with the commas around
them. This fills the entry with an empty spelling, whose words are removed instead
of corrected. You can edit that entry yourself:

```json
{
  "": ["uh", "uhh", "um"]
}
```

Words you already listed are kept. Joined forms such as “uh-huh” stay. Words that
are also real words or abbreviations, like “er” or “mm”, are not included.

Choose **Edit dictionary file…** to review or remove entries in TextEdit.
Keep the document as plain UTF-8 JSON with one key per spelling.

```json
{
  "Moonspire": ["moon spire", "moon sphere"],
  "Zelvona": ["zel vona"],
  "Veloran": []
}
```

By default the file is `~/Library/Application Support/InkVoice/custom-vocabulary.json`.
Changes take effect on the next transcription. If the JSON is invalid or the
selected folder becomes unavailable, InkVoice keeps the last valid entries
in memory and blocks edits through the add-word dialog until the issue is fixed.

**Choose dictionary location…** selects a folder. If it already contains a
dictionary and yours is available, choose **Use existing**, **Replace**
or **Cancel**. An empty destination receives a copy of the active dictionary.
**Use default location** follows the same rules. The previous file stays in
place. A folder managed by a sync service may share its contents. Choose a
local folder to keep vocabulary on this device.

### Test a synthetic dictionary

After generating the synthetic clips above, create a new
`.local/test-vocab.json` containing `{"BlueNotebook": ["blue notebook"]}`.
Use a separate test file and leave any existing dictionary untouched.
Run `sh Tools/vocab-try.sh .local/comparison/everyday.wav` to build the
vocabulary evaluator and check the replacement count. The evaluator compares against a neighboring `.txt` file
when present. Update the synthetic reference in a disposable copy if the
desired spelling changes. Output contains aggregate counts only.

## Release builds

Run `sh Scripts/release.sh --rehearse` to build a disposable offline test
image and verify signatures with a temporary key. The script downloads the
pinned Sparkle SDK on first use. The test feed points to an invalid domain.
Never distribute rehearsal outputs. A production build uses
`sh Scripts/release.sh --release` with the matching Keychain identity and
public key in `.local/update-public-key`. Keep the signing key in Keychain.
Use a new version and increasing build number for each release. Publish
the DMG, its checksum and the unmodified signed appcast together under the
matching version tag. The script does not upload files.

## Working with local data

Keep personal recordings, transcripts, downloaded models, and credentials
out of Git. Use the ignored `.local/` directory for private test data.
