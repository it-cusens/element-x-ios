# SENS's changes to Element X

This is [Element X iOS](https://github.com/element-hq/element-x-ios) with a few changes for SENS members. Branch `sens` starts
from an Element release and takes in the next one about once a month. Plan and tasks: `it-cusens/sens-chat`.

| Change | Where |
|---|---|
| Name, icon, app ID, permissions | `SENS/override.yml` |
| Signs in to SENS only, with our links and no "Create account" | `SENS/Sources`, `AppSettings.swift` |
| A new phone confirms itself with the recovery key that SENS keeps, also later if the key service was down, and a confirmed one stores it when it's missing | `SENS/Sources/Keys`, one place in `AuthenticationService.swift` |
| Our own wording for Element's texts: a text with the same key replaces Element's. English (US) uses our English too. Romanian says "tu" in plain words, also for texts with a number | `SENS/Resources/ElementTexts.xcstrings`, one place in `Strings.swift` and its template |
| Our own wording for the iPhone's permission questions, and Romanian names for the pictures compared on two devices | `InfoPlist.strings` (`en`, `ro`) and the new `ro.lproj/SAS.strings` in `ElementX/Resources/Localizations` |
| A message from before someone joined says so in plain words and doesn't look like an error | `ElementTexts.xcstrings`, `EncryptedRoomTimelineView.swift` |
| The key that SENS keeps, its history and the opt-out in the settings, instead of Element's key settings | `StoredKeySection.swift`, `StoredKeySettings.swift` in `SENS/Sources/Keys`, `SecureBackupScreen.swift` |
| When SENS's key doesn't confirm a new phone, the confirm screen says why: the key service can't be reached (with "Try again"), or there's no key that works. A member who opted out sees the usual text. When the key does confirm the phone, an open identity reset closes | `StoredKeyCheck.swift`, `ConfirmScreenHeader.swift` in `SENS/Sources/Keys`, `Help.xcstrings`, `IdentityConfirmationScreen.swift` and its coordinator, `OnboardingFlowCoordinator.swift` |
| "Can't confirm?" offers help before the identity reset | `SENS/Sources/HelpBeforeReset.swift`, `IdentityConfirmationScreen.swift` |
| A help button on every screen before the list of conversations on which someone can get stuck, because members can't ask in the chat there. It shows our address and opens an e-mail with the app's version and whether the phone is confirmed, nothing else | `SENS/Sources/HelpButton.swift`, `HelpBeforeReset.swift`, `Help.xcstrings`, `AuthenticationStartScreen.swift`, `IdentityConfirmationScreen.swift`, and `AuthenticationFlowCoordinator.swift`, `OnboardingFlowCoordinator.swift`, `EncryptionResetFlowCoordinator.swift` |
| "We can't reach SENS" with "Try again" instead of a bare "Error" at sign-in | `SENS/Sources/ServerUnreachable.swift`, `AuthenticationStartScreenViewModel.swift` |
| Members stay signed in when an update moves the app's folder (builds for a free Apple ID) | `SENS/Sources/SessionFolders.swift`, `RestorationToken.swift` |
| No grey mark beside a message whose key didn't come straight from the sender's device. On a new phone that's every older message, because their keys come from the backup. The message's menu still says so, and red marks stay | `SENS/Sources/ShownAuthenticity.swift`, `TimelineItemSendInfoLabel.swift`, `EventBasedTimelineItemProtocol.swift` |
| The banner about a member's changed identity shows only in private chats, and always for people one has verified | `RoomScreenViewModel.swift` |
| The conversation list shows the space under each room's name, with the symbol for spaces, because every branch has rooms with the same name. SENS General is green, and all branches ("Filiala …"), all commissions ("Comisie …"), all departments ("Departament …") and all other spaces have one colour for each of the four groups. The letter in place of a space's picture has the colour of its name, and a branch has the letter of its place. In several spaces, the smallest one counts | `SENS/Sources/RoomSpaces`, `HomeScreenModels.swift`, `HomeScreenViewModel.swift`, the three cells in `HomeScreen/View`, `LoadableAvatarImage.swift`, `PlaceholderAvatarImage.swift` |
| A notification or a ringing call names the branch beside the room, for example "Anunțuri · Cluj" | `NotificationSpace.swift` in `SENS/Sources/RoomSpaces`, `AccountSettings.swift`, `HomeScreenViewModel.swift`, `NotificationContentBuilder.swift`, `NotificationHandler.swift` |
| No lines between the messages about members who change their name or picture, join or leave, as in our Element on the web. Invitations still show, and so do members who are removed or banned | `HiddenLeaves.swift` in `SENS/Sources/Timeline`, `JoinedRoomProxy.swift`, `TimelineController.swift` |
| Members can jump to the first unread message in a conversation (Element has it only in test versions). When many unread messages load while scrolling up, the SDK can put the line "New" up to 20 messages too low, with and without the button | `AppSettings.swift` |
| Threads are on for everyone (Element has them in Labs). Unread replies count in the conversation list and on the app's icon until the member has been in the conversation. They have a dot on the threads button, in the list of threads and under the message that started the thread until the member has read them. In that list, the name of whoever started a thread is only the title, not also in front of their messages | `SENS/Sources/Threads`, `AppSettings.swift`, `AccountSettings.swift`, `ClientProxy.swift`, `HomeScreenViewModel.swift`, `NotificationService.swift`, `RoomScreen.swift`, `RoomScreenViewModel.swift`, `RoomThreadListScreen`, `RoomThreadListServiceProxy.swift` |
| Everyone has the filters for mentions and for invitations above the conversation list (Element has them switched off). The one for invitations comes first and is there only while there are any. "Unread" and "Mentions" also list a conversation for new replies in its threads, which the SDK's filters leave out | `ThreadsInFilters.swift` in `SENS/Sources/Threads`, `AppSettings.swift`, `RoomListFilterModels.swift`, `RoomSummaryProviderProtocol.swift`, `RoomSummaryProvider.swift`, `HomeScreenViewModel.swift` |
| The line under a message shows the server's number of replies, because the SDK's is often too low, and it no longer looks as if it's loading for good. It also stays under older messages when the app is opened again. In a thread, a button goes up to the message that started it | `RoomThreads.swift`, `ThreadsInTimeline.swift`, `TimelineViewModel.swift`, `TimelineThreadSummaryView.swift`, `TimelineTableViewController.swift`, `ThreadTimelineScreen.swift` |
| Where most members write only in threads ("Anunțuri"), a line says how to answer instead of the box for messages, a message's menu offers only "Reply in thread", swiping a message opens its thread, a reply typed into a notification goes into the thread, and a thread there offers no polls and stickers | `OnlyInThreads.swift` in `SENS/Sources/Threads`, `Threads.xcstrings`, `RoomScreen.swift`, `TimelineItemMenuActionProvider.swift` and where it's used, `TimelineItemBubbledStylerView.swift`, `TimelineView.swift`, `TimelineViewModel.swift`, `ThreadTimelineScreen.swift`, `RoomAttachmentPicker.swift`, `AppCoordinator.swift` |
| `maria.pop` instead of `@maria.pop:cusens.eu` in the conversation list, and wherever a sender has no name or shares it with someone. People on other servers keep the full address | `SENS/Sources/Names`, `RoomSummary.swift`, `TimelineItemSender.swift`, `RoomStateEventStringBuilder.swift` |
| Names instead of Matrix addresses on all other screens. `maria.pop` shows beside a name only where it's needed to tell people apart, or where a person is the subject. The profile copies the full address without showing it | `SENS/Sources/Names`, `ShortAddress` and `SameNames` in Element's files |
| In a private chat, the conversation list shows the other person's last message without their name, because the title is that name already | `SENS/Sources/Names`, `RoomSummaryProvider.swift` |
| A person's office in SENS, for example "Vicepreședinte" or "Copreședinte · Cluj": the highest one beside the name over a message, all of them in the member list and on the profile. They are official titles, so they are Romanian on every phone. They come from Authentik through a list that only our bot can write, in the room "General" (`docs/organigram.md` in the Infrastructure repository). The small frame around it is there because nobody can type one into their name. An office is never cut off, it moves under the name instead. No office shows once the list is 50 hours old, or the server hasn't answered for an hour | `SENS/Sources/Roles`, `TimelineItemBubbledStylerView.swift`, `TimelineItemAccessibilityModifier.swift`, `RoomMembersListScreenMemberCell.swift`, `AvatarHeaderView.swift`, one place in `AuthenticationService.swift` |
| People are found by their office, their branch or both ("copresedinte prahova"), in any order and without diacritics: in the search tab, when starting a chat, inviting, forwarding and sharing, and in member lists. Rooms are found by their branch too ("anunturi cluj"), and these lists show it, as do the suggestions of the iPhone's share menu ("Search" below) | `SENS/Sources/Search`, `SENS/Sources/Roles`, `NotificationSpace.swift`, `SearchScreen`, `MessageForwardingScreen`, `RoomSelectionScreen`, `StartChatScreen.swift`, `InviteUsersScreen.swift`, `RoomChangeRolesScreenRow.swift`, `SelectedItemsCarousel.swift`, `UserSessionFlowCoordinator.swift`, `UserDiscoveryService.swift`, `RoomMemberDetails.swift`, `RoomSummary.swift`, `RoomSummaryProvider.swift` and its protocol, `TimelineController.swift` |
| A request to confirm a device that arrives while the app is paused, or during another confirmation, still shows for as long as it's valid (10 minutes) | `SENS/Sources/DeviceRequests`, `ClientProxy.swift`, `SessionVerificationControllerProxy.swift` and its protocol, `RootFlowCoordinator.swift` |
| Quiet hours: between two times that the member sets, notifications arrive without a sound and wait in the list. Private calls and messages that name the member still make a sound, if the member wants that. An "@room" doesn't | `SENS/Sources/QuietHours`, `NotificationServiceExtension.swift`, `NotificationHandler.swift`, `NotificationSettingsScreen.swift` |
| The code that Apple passes on with a notification, so that the app finds the right account, can't be traced back to a member's name | `ClientProxy.swift` |
| A bell in the bar of a thread switches notifications about its replies off and on. Our server decides who gets them: replies are quiet until a member opens the thread or writes in it | `SENS/Sources/ThreadNotifications`, `ThreadTimelineScreen.swift`, `ThreadTimelineScreenCoordinator.swift` |
| "Send later": holding the send button, or "+", schedules a message for a time in the next 24 hours. A line above the composer leads to the room's scheduled messages, to change or cancel them. A row in the settings leads to those of all rooms, to change their time or cancel them. One that the server didn't send says so there | `SENS/Sources/SendLater`, `ComposerToolbar.swift`, `RoomAttachmentPicker.swift`, `RoomScreen.swift`, `RoomScreenCoordinator.swift`, `SettingsScreen.swift` and its coordinator, `AccountSettings.swift`, `ClientProxy.swift` and its protocol |
| Event cards: "Event" under "+" sends a meeting with its time, place, link to join online and details, and members answer "I'm coming" or "I can't" on the card. Everyone sees who's coming. Whoever made the card can change or cancel it, and the others are told. "Add to calendar" opens Apple's own page | `SENS/Sources/Events`, `Events.xcstrings`, `PollRoomTimelineItem.swift`, `PollView.swift`, `RoomTimelineItemFactory.swift`, `RoomEventStringBuilder.swift`, `TimelineItemMenuActionProvider.swift`, `TimelineModels.swift`, `TimelineViewModel.swift`, `TimelineView.swift`, `RoomAttachmentPicker.swift`, `RoomScreenCoordinator.swift`, `RoomFlowCoordinator.swift`, `ClientProxy.swift` and its protocol |
| "Ask people to confirm" under "+", or in the menu of one's own message: the readers confirm an announcement with one tap on "I've read it", and its author sees how many have, and who hasn't yet, by branch ("Confirmations" below) | `SENS/Sources/Confirmations`, `PollStart.swift` in `SENS/Sources/Events`, `Confirmations.xcstrings`, `PollView.swift`, `PollRoomTimelineItem.swift`, `PollRoomTimelineView.swift`, `RoomTimelineItemFactory.swift`, `RoomEventStringBuilder.swift`, `TimelineItemMenuAction.swift`, `TimelineItemMenuActionProvider.swift`, `TimelineInteractionHandler.swift`, `TimelineModels.swift`, `TimelineViewModel.swift`, `TimelineView.swift`, `TimelineItemBubbledStylerView.swift`, `RoomAttachmentPicker.swift`, `RoomScreenCoordinator.swift`, `ClientProxy.swift` and its protocol |
| A "GIF" button in the message box while it's empty, with a search at GIPHY. GIFs play in the conversation, other apps show a link ("GIFs" below) | `SENS/Sources/Gifs`, `Gifs.xcstrings`, `ComposerToolbar.swift` with its models and view model, `MessageComposer.swift`, `TimelineItemMenuActionProvider.swift`, `SearchScreenModels.swift`, `RoomTimelineItemView.swift`, `RoomTimelineItemFactory.swift`, `EventBasedTimelineItemProtocol.swift`, `TimelineItemBubbledStylerView.swift`, `TimelineItemSendInfoLabel.swift`, `Info.plist`, `SENS/override.yml` |
| The stickers kept in the space SENS General can be sent in private chats too, and stickers from the iPhone's keyboard arrive as pictures instead of empty ("Stickers" below) | `SENS/Sources/Stickers`, `ImagePackProvider.swift`, `ClientProxy.swift`, `MessageComposerTextField.swift`, `MediaUploadingPreprocessor.swift` |
| Members add a computer or a second phone by scanning a code (Element has it switched off). The steps name an address of ours that shows the code at once, and closing the web page early no longer looks like a failure | `AddComputer.xcstrings`, `AppSettings.swift`, `QRCodeLoginScreenModels.swift`, `QRCodeLoginScreenViewModel.swift` |
| A third tab beside the conversations with the SENS apps that the member may open. A tap opens the browser, where the member is usually signed in already ("Apps" below). The list comes from our server, so nothing here has to follow a new app | `SENS/Sources/Apps`, `UserSessionFlowCoordinator.swift`, `ClientProxy.swift` and its protocol |
| iOS says our name, not "ElementX", when it asks whether to open the sign-in page | `SENS/override.yml`, `ElementX/SupportingFiles/Info.plist` |
| A call goes on in a small window when it's made small, and if that window can't open, the call's screen stays. The first half is Element's own repair (6699), taken before its release together with one for VoiceOver on the filters (part of 6706). Where they conflict with the next release, take Element's | `RootFlowCoordinator.swift`, `Screens/CallScreen`, `RoomListFiltersView.swift` |
| In an account without rooms, or with only a space, such as a volunteer's before the first invitation, a link to a room no longer shows "Loading" until the app is started again. Element is repairing this too (issue 6720): then ours can go | `SENS/Sources/AccountWithoutRooms.swift`, one place in `ClientProxy.swift` |
| Our logo on the start and confirm screens | `app-logo.imageset` |
| SENS's look: warm paper, dark green buttons, leaf green for one's own messages, and in the lists and on the threads button a small dot for something new without a number, lime on the dark screen. The dark screen keeps Element's neutral background. Layout, sizes and fonts stay Element's ("Look" below) | `SENS/Sources/Look`, `CompoundColors.swift`, `HomeScreenRoomCell.swift`, `HomeScreenInviteCell.swift`, `RoomSpaces.swift`, `ThreadsInTimeline.swift`, `background-color.colorset`, `accent-color.colorset`, `background-bottom.imageset` |
| "Search in conversation" on a conversation's details page finds messages back to the first one, in encrypted conversations too. It works without diacritics, with unfinished words and with other endings ("sedinta cluj" finds "ședințele din Cluj"). The search tab finds messages by the same words now, but still only those of the last three months ("Search in a conversation" below) | `SENS/Sources/SearchInRoom`, `RoomDetailsScreen`, `RoomFlowCoordinator.swift` and its state machine, `SpaceSettingsFlowCoordinator.swift`, `JoinedRoomProxy.swift` and its protocol, `SearchServiceProxy.swift` |
| A message that is already written keeps its words, mentions and keyboard when formatting is switched on or off. A small button at the end of the message box opens the bar, and selected words have "Format" in their menu. With the bar closed, the message keeps its formatting until it is sent. A space right after a tap on Bold, or at the start of a line, shows, and the cursor stays where it belongs: Element's library (2.42.1) takes such a space for its own sign for "empty" | `SENS/Sources/Formatting`, `ComposerToolbarModels.swift`, `ComposerToolbarViewModel.swift`, `ComposerToolbar.swift`, `MessageComposer.swift`, `MessageComposerTextField.swift` |
| A deep green header on the tabs and in conversations, threads, the list of threads and spaces, with white titles and buttons a little lighter than the green, also for joining a call. The back button is the system's, with a picture of ours for the arrow | `GreenHeader.swift` in `SENS/Sources/Look`, `HomeScreen.swift`, `SpacesScreen.swift`, `SpaceScreen.swift`, `SearchScreen.swift`, `AppsScreen.swift`, `RoomScreen.swift`, `RoomCallControlsToolbar.swift`, `ThreadTimelineScreen.swift`, `RoomThreadListScreen.swift`, `TimelineMessageSelectionToolbar.swift`, `RoomHeaderView.swift`, `JoinCallButton.swift`, `VerificationBadge.swift`, `AvatarSettingsButton.swift` |
| Rooms have a slanted picture, like SENS's logo, and people a round one | `SlantedShape.swift` in `SENS/Sources/Look`, `LoadableAvatarImage.swift`, `RoomAvatarImage.swift`, `TombstonedAvatarImage.swift`, `CreateRoomScreen.swift`, `RoomDetailsEditScreen.swift` |
| The start screen shows the landscape from SENS Participă, with the buttons on a sheet in front of it | `StartSheet.swift` in `SENS/Sources/Look`, `SENS/Resources/Look.xcassets`, `AuthenticationStartScreen.swift`, `launch-background.imageset` |
| Compiles with Xcode 26.6 as well, for GitHub's ordinary Macs | `Backports.swift` |
| A debug build started with `SENS_TEST_SERVER_PORT` signs in at a test server on the same computer, never at another address | `SENSConfiguration.swift` |
| No analytics, crash reports or maps from Element's services | `Components/Secrets/Secrets.swift` |

Our code lives in `SENS/`. In Element's files, look for `SENS:`.

## Build

`xcodegen`, then open `ElementX.xcodeproj`. Don't commit the project it generates: Element's version stays in the
repository, so that taking in a release doesn't conflict.

On one's own iPhone with a free Apple ID (7 days per build, no notifications, no sharing from other apps):

```bash
SENS_FREE_APPLE_ID=YES xcodegen
xcodebuild -scheme ElementX -destination 'platform=iOS,name=<iPhone>' -derivedDataPath build \
  -allowProvisioningUpdates -skipMacroValidation -skipPackagePluginValidation DEVELOPMENT_TEAM=<team>
xcrun devicectl device install app --device '<iPhone>' build/Build/Products/Debug-iphoneos/ElementX.app
```

## Tests

For each pull request into `sens`, GitHub checks the Romanian texts and runs our own tests (`.github/workflows/sens.yml`). It does
that on its ordinary Mac (`macos-26`, Xcode 26.6), because Element's choice, `xcode-27`, rarely gave us a machine. When GitHub
has no Mac at all, it cancels the job after about 20 minutes: start it again later, or run the tests on one's own Mac. Code that
needs the iOS 27 SDK goes between `#if compiler(>=6.4)` and `#endif`. A new test class only runs there once it's in that file.

`SENS/Tests/WholeApp/run.sh` tests the whole app, on GitHub and on one's own Mac: sign in, read an old message on a new device,
and confirm a device. It starts a private copy of our servers with made-up people, plays the member's other device itself, and
says which test failed. Run it before taking in a new Element release, too. With Docker running it needs nothing else. Without
Docker it needs Rust and Python, and about 10 minutes the first time. When the live servers get a new version, change it in
`SENS/Tests/WholeApp/server/server.sh` as well.

## Take in a new Element release

```bash
git fetch https://github.com/element-hq/element-x-ios tag release/<version>
git merge release/<version>
```

Then check that `RecoveryKeeper.confirm` is still called right after sign-in, before the first sync, and that
`NewDeviceCheck` is still asked before each start of the sync. It can go once the SDK no longer drops a request from a device
it doesn't know yet (`VerificationMachine::receive_any_event` in `matrix-sdk-crypto`; still so in 26.12.17).

`SENS/Tools/check-romanian.py` lists the texts that need ours: new ones that Element has only in English or with
"dumneavoastră", and ours that no longer fit Element's. New texts for members go past a Romanian reviewer.

## Look

Element's colours have names such as `bgCanvasDefault`, and `Color.compound.override` replaces them while the app runs. `SENSLook.swift`
says which of our colours goes where, `Shade.swift` has the colours for the light and the dark screen and for "Increase Contrast".
`ShadeTests` checks that texts can be read. Element's bubbles and the colours for people's names can't be replaced that way, so three
constants in `CompoundColors.swift` are variables now. After an Element release, look for new names in `CompoundColorTokens`.

Links stay blue. Warnings stay red, in a tone that can be read on our bubbles too.

What still has Element's look: letters in place of pictures in notifications (always round there), the screen for sharing from other apps,
the picture on the screen that asks about notifications, blocks of code in messages, the red button that takes rooms out of a space, and
calls, which are a web page of Element's. A private chat for which somebody set a picture of its own counts as a room, so it's slanted.

On an iPad only the side bar has the green header: beside it, iOS writes the time and the date in black at the top of the screen. The
buttons in the side bar and on iOS 18 have no lighter circle, like the system's own. iOS 26 always draws dark glass behind the arrow for
going back, so the arrow is a picture that covers it (`BackArrow`). Look at it after each new version of iOS.
`GreenHeaderTests` fails if iOS no longer takes the picture, but it can't see the glass.

## Threads

The SDK counts unread replies for each thread, but its Swift interface doesn't pass that on, and it leaves them out of the
room's numbers. So `MemberThreads` asks the server when the app opens and then at most once a minute, while something changes
in the list. In between it adds the replies that the SDK reports.

The number beside a conversation leaves out the replies that were there when the member was last in it. The phone remembers how
many that were in each thread (`seenRepliesByRoomID`), because the server only knows whether a thread was read.

Our server has an address of its own for this, `/_synapse/client/eu.cusens/unread_threads` (`unread_threads.py`, role `matrix` in
the Infrastructure repository). A server without it is asked through `/sync`, at most every ten minutes, because it goes through
all of the member's rooms: about a second of work for 200 rooms, also if the filter names only some of them. **Never add `since`
to that request**: the server would delete the encryption keys that wait for the phone.

The SDK also keeps older messages on the phone without saying that they started a thread (`strip_relations_from_event`). Once the
app is opened again, nothing in the conversation would lead to those replies. So `RoomThreads` asks the server for the threads of
an open conversation, 20 at a time and only as far back as its messages go.

Known limits:

- "Unread" above the conversation list is for what a member gets notified about. A conversation that's muted, or set to mentions
  only, can have a grey dot and isn't listed.
- A thread that was read on another device keeps its mark here until the next time the app asks.
- Each phone or tablet remembers for itself which conversations the member has been in since the last reply.
- If a thread is read on another device while the app is closed, and at least as many new replies arrive as there were before,
  the number beside the conversation is too low or missing. The thread has its dot. To put that right, the server's answer would
  have to say when each thread was last read.
- If someone deletes an unread reply that no longer counted, the other unread replies of that thread count again until the
  member opens the conversation.
- In an encrypted room the server can't see who a reply names. The "@" is there as long as the app runs, and after that the
  thread has an ordinary mark.
- Without a connection, older messages have no line for their thread. The threads button at the top still leads there.

Matrix has no level for "only in threads". The server's module `threads_only.py` (role `matrix`) refuses a message outside a thread
from members below the room's general level (`events_default`) who may still send messages (`m.room.message`). The app reads the
same two levels. Known limits:

- Element's own apps show the box for messages there, and a message outside a thread stays "not sent" with them.
- Where threads are off (the default in Element's own phone apps), replies in threads stand between the announcements.
- In an encrypted room members can only read.
- What someone shares into such a conversation from another app isn't sent.
- A deleted reply leaves "Message deleted" between the announcements, because a deleted message no longer says which thread it was in.

After an Element release, check if the SDK now hands over `unread_notifications` for each thread and the right number of
replies (matrix-rust-sdk pull request 7516, element-x-ios issue 4789), also for older messages after a restart. Then our part
can go.

## Search

The offices come from the same list as the ones beside people's names. It has only people's addresses, so the first search for an
office asks the server for the names and pictures of everyone in the room "General". The app keeps those of the people in the list, in
memory only, and asks for new ones after an hour.

- The search tab shows people with the office below the chats. A tap opens the person's profile, with all offices and a button to
  write to them. Someone with a private chat in the list above isn't shown again.
- Most words are found unfinished and in all their forms: "co-președinte", "copreședintă", "coordonator", "Prahovei", "S1". "Președinte"
  also finds "Copreședinte" and "Vicepreședinte". Words like "filiala", "județul" or "responsabil" may be there or not. A text of one or
  two letters only finds whole words, for example "IT". The lists of words are in `SearchWords.swift`.
- When starting a chat or inviting, people with the office come before those who only typed it into their name.
- The line with the office under a name comes from our list, nobody can type it. That's why forwarding and sharing show the number of
  members under a group without a branch and address, not their names as Element does.
- A private chat stands for the other person only while both are in it.

Known limits:

- Only people with an office are found by their branch, because the list has no others. That is on purpose.
- Only people in "General" can search for offices, and only people in "General" are found.
- Nobody is found while the server doesn't hand out the names. After a failure, the app waits a minute before it asks again.
- When forwarding or sharing, a person is found only if there is a private chat with them already.
- The search tab finds a person without a private chat only by an office or a branch, not by the name alone.
- Starting a chat and inviting need three letters, as in Element, so "IT" finds nobody there.
- A tap on a person in the search tab opens the profile in the tab with the chats.
- Suggestions after "@" and "#", adding rooms to a space, and the list of public rooms work as in Element.
- Suggestions in the iPhone's share menu from before this version have no branch until someone writes in the chat again.
- A long office can be cut off with "…" in the lists where one picks a chat or a person. The search tab and the profile show all of it.

## Search in a conversation

The app reads the conversation back, 250 messages at a time, and compares the words itself. The server only sees that older messages
are loaded and which one is opened, never what somebody looks for. It stops when it has found 30 messages, goes on when the member scrolls down to them, and
pauses while another screen covers the results.

- A message has to have all the words. Which endings belong together is in `MessageSearch.swift`: rules for nouns and adjectives, no list
  of words. Verbs are mostly found by their beginning ("trimit" doesn't find "trimis"), and "om" doesn't find "oameni".
- Names of files, captions, and the questions and answers of polls count too. What's inside files and voice messages doesn't.
- The search tab asks the SDK's index of all conversations. That one only knows words that are spelled the same, any one of them is
  enough, and it fails at "19:00". So `SearchServiceProxy.swift` passes on a text that asks for all words in all their forms and
  spellings (`MessageSearch+Index.swift`). It isn't logged, also not in errors.
- A reply in a thread opens right on top of the results, everything else in the conversation, which opens there once more.

Known limits:

- Messages for which the phone has no key can't be searched. The app says how many there are, without those from before the member joined.
- Once its cache is empty, the phone has to load older messages from the server again. Without internet, the app says so.
- What was read stays in the phone's encrypted cache, as if the member had scrolled up. So the open conversation below has the older
  messages too, and the search tab finds them as well.
- In long words, the search tab goes by the beginning only: there, "comisia" also finds "comision".

After an Element release, check if the SDK's index can fold diacritics or be asked for one conversation (`matrix-sdk-search`).

## Send later

Our server sends the messages itself (MSC4140, `max_event_delay_duration` in the `matrix` role), so the phone can be off. It
keeps the list too, and each of the member's phones shows the same one, but without the texts of encrypted messages.

The server drops a message without telling anyone when its sender may no longer write in the room at that time. So
`PlannedMessages` remembers what it saw planned. When something has gone from the list after its time, it looks for it in the
room, where the sender's own messages carry the ID they had while they were planned. If it isn't there, it shows as not sent.
What the phone remembers is in a file that stays out of its backups and goes when the member signs out.

Known limits:

- An encrypted message is locked for those who are in the conversation, or invited, when it's planned. The app says before that
  whoever joins later may not be able to read it. They see "Waiting for this message", which doesn't go away.
- Only the phone that planned an encrypted message knows its text. Another one shows that there is a message, and can cancel it.
  The same goes for the same phone after signing out or installing the app again.
- Calls can put encrypted events of their own into the server's list. Theirs wait for whole seconds, so ours always wait for an odd
  number of milliseconds, and the app only shows those.
- Only text, not in threads and not for replies. The text can only be changed in the room itself.
- A message that the member cancelled or changed on another phone shows as not sent on this one if the app wasn't opened in between.
  "Not sent" only shows on a phone that had seen the message planned.
- In a room that gets encrypted after a message was planned, that message still arrives without encryption. The room still shows it.
- With Synapse's usual limit (`rc_message`), about ten of one member's messages can go out at the same time. The server drops the
  others, and they show as not sent.
- Planned messages still go out after the member signs out, or removes the phone from their account. The same goes for an account
  that is only locked: suspend or deactivate it to stop them.
- Element on a computer doesn't show planned messages.

## Event cards

An event card is a poll (MSC3381) with two answers that always have the same IDs. The details are in a field beside it, `eu.cusens.event`,
and in words in the question. So other apps show an ordinary poll that says the same, and answers from there count too. Our server
needs nothing new.

The SDK can't send that field with its own function for polls, so `EventCards` sends the whole message (`sendRaw`), which encrypts it
where the room does. The timeline reads the field from the JSON of the message. A change is an ordinary edit (`m.replace`) that keeps
the answers' IDs, so the answers stay. A new title, time, place or link, and cancelling, also send a reply to the card that mentions those
who said that they're coming: an edit by itself notifies nobody. That message is what counts if a card ever shows something else.

An online meeting has a link that the organiser pastes, usually from Meet SENS, which doesn't let other apps make meetings today. Only
complete `https://` links count, and no front pages. Element's own apps don't open links in polls, so the link follows once more as a message that notifies
nobody (`m.notice`).

A poll only becomes a card if its words say the same as the field. Otherwise people with another app would answer something else,
or open another link. So whoever changes these words in the app has to go on reading the old ones too.

Known limits:

- Element on a computer goes on showing the old words of a card that changes while the page is open. The reply has the new ones.
- Where only some members can write, the others can answer only if the room's power levels allow it for `org.matrix.msc3381.poll.response`
  (our server does that for new rooms without encryption). Otherwise they see no buttons, and the form says so.
- Don't change or end a card with another app. Changed there, it's an ordinary poll in ours too. Ended there, nobody can answer any
  more, and the card can go back to what it said before its last change. Its author can still cancel it, which tells the others.
- Deleting a card leaves the message with its link. After a new link, the message about the change says that the old one is no longer valid.
- No reminders, no repeated events, no limit on places. Entries in a member's calendar don't change with the card.
- Cards can't be made in threads or forwarded, like Element's polls. Notifications still call them a poll.
- In the list of all polls, a card shows how many are coming, but not who, and has no "Add to calendar". It also offers the answers
  where a member may not write, like Element's polls there.
- Its author can't delete a card that others have answered while it's still open, only cancel it. Element on a computer can.

After an Element release, `EventsInTimelineTests` shows whether polls still become cards.

## Confirmations

A request to confirm an announcement is a poll of its own (MSC3381), right below the announcement, with one answer that always has the
same ID. So the announcement stays an ordinary message with its links, files and changes, and people with another app can answer too.
Its words are always Romanian, because everyone in the conversation reads the same message. They quote the announcement: the list of
conversations shows only the newest message, and that's the request. A request for an older message is an answer to it.

A poll only becomes a card if it has our answer, the question is nothing but our words with a quote, and nobody has changed it since.
Otherwise the button could confirm something else than the card says. The card shows the quote above the button. Whoever changes these
words in the app has to go on reading the old ones too.

The app knows who has confirmed from the poll, as every app in the conversation can. Whoever asks is told so before it's sent. Only the
author's app also shows who hasn't: everyone who is in the conversation now, without our bot. Branches come from our server
(`/_synapse/client/eu.cusens/room_branches`, role `matrix` in the servers' repository), because Matrix shows the members of a space only
to those who are in it. It answers whoever writes in an announcement room. Without an answer, the list is by name.

An announcement notifies once. The request right below it has the `msgtype` of a notice, for which Matrix's own rules don't notify, unless
someone switched notifications for bots on. A request for an older message notifies like every poll, if the server has Matrix's rules for polls
(MSC3930).

When an old message is opened from the pinned ones or from a link, only the part around it is loaded, and later confirmations are missing
from the poll. Then the card asks our server for all of them (Matrix's own `/relations`). In an encrypted room it can't, and the card
says what to do instead of showing a wrong number.

Known limits:

- No reminders. Nobody can take back a confirmation in our app.
- Whoever joins later counts as "not yet". Whoever has left counts neither as confirmed nor as missing.
- If the announcement is changed or deleted later, the quote and the confirmations stay. The author can delete the request.
- Not in private chats, in threads, or where members can't answer polls, for example in encrypted rooms where only some write.
- Element's old app for the iPhone (Element Classic) doesn't show a poll with a single answer. The announcement still shows there.
- An announcement and its request are two messages. If the connection fails in between, the author is told how to ask again. When the
  server's answer gets lost, the app can't know whether they were sent, so it says what to look for before trying again.
- In groups where everyone writes, everyone can ask, also several times for the same message.
- Not for voice messages and locations. Element's list of all polls shows the request with the count only.

## GIFs

A GIF is an ordinary message: its text is GIPHY's address with the size behind it (`…/giphy.gif?…#480x270`), its HTML is a link with
the word "GIF". So the conversation list, notifications and other apps say "GIF" by themselves, and only our app plays it. GIPHY allows
neither copies nor a server in between: each phone asks GIPHY itself, for the search and for each GIF, and keeps nothing after it's closed.

The key is a build setting and never in the repository. Without it there's no button, and GIFs from others still play. Keep it in a file
outside the repository. Xcode prints every setting into the build's log, also those from a file, so the last part takes the key out:

```bash
echo "GIPHY_API_KEY = <key>" > <file>.xcconfig
xcodebuild … -xcconfig <file>.xcconfig 2>&1 | sed -f <(sed -E 's|.*= (.*)|s/\1/KEY/g|' <file>.xcconfig)
```

Xcode's own logs in the folder with the build (`Logs`, `Build/Intermediates.noindex`) keep it, so don't pass that folder on.

A free key allows 100 requests an hour for all phones together. So the app asks once when the search opens and once per search, never
while someone types, and says so in plain words when they're used up. The mark "Powered By GIPHY", the order of the results and the
addresses have to stay as they are, or GIPHY can take the key back.

Only addresses at GIPHY's own servers for pictures count as a GIF, also after a redirect, and at most 10 MB and 2000 pixels a side are
loaded. If the HTML says something else than "GIF", the message stays a text, because other apps would show that. The requests have no
cookies and don't name our app. With "Reduce Motion" a GIF stands still until it's tapped. Whoever hides pictures in the settings loads
nothing from GIPHY before a tap.

Known limits:

- GIPHY sees the internet address of everyone whose phone plays a GIF, and the search words of whoever searches. Its addresses have
  parameters of their own, by which it could tell that several people opened the same GIF. The privacy notice has to say so.
- Whoever builds the app can read the key in it, as in every app with GIPHY.
- For about one GIF in seven GIPHY has no file of 2 MB at most. Then the one from the list is sent, which is only 200 pixels wide.
- A GIF can't be edited, only deleted. If GIPHY takes it down, the message says that it couldn't be loaded.
- While the bar for formatting is open there's no button.
- Element on the web and on Android shows the link.

## Stickers

Element sends stickers from sets that are kept in a room or a space (`m.room.image_pack`), and has no screen yet to make one. Ours is in the
space SENS General. The library finds it in the rooms below that space, and `StickersForEveryone.swift` in all others, private chats too.
"Sticker" under "+" shows only if there's a set.

The iPhone's keyboard puts its stickers into the text, where Element loses them. They're taken out and sent like a pasted picture, as PNG,
with nothing behind them. That also keeps them encrypted, unlike the stickers of a set, which are public pictures.

Known limits:

- A moving sticker from the keyboard stands still.
- A sticker from the keyboard doesn't answer a message, like every picture that is sent from there. In the text of a picture it's taken out
  and not sent, and in a message with formatting Element still loses it.
- Element on the web and on Android shows the stickers and can't send them.

## Apps

A tap hands the address to iOS. An installed app only opens instead of the browser if that app and the address name each other.
None of ours is known to do that, so the page says "browser".

Whether the member has to sign in there:

- Usually not: our app signs in through Safari's own window, which shares Authentik's cookie with Safari. It lasts 60 days.
- Once, if the phone was added by scanning a code, if another browser is the default one, after signing out of SENS, or when the 60
  days are over.
- The webmail always asks for the address and the password. It doesn't use the SENS sign-in.

Our server decides which apps the list can have, and in which order: for now Docs, Email, Drive, Plan, Meet, Forms and
"Comisii și departamente" (`element_keys_menu_apps` in the Infrastructure repository). Authentik decides who sees which of them, and
has the names, lines and pictures.

The list stays when the server can't be reached. An SVG picture shows as the app's first letter, because iOS can't read it.

## Not there yet

- Notifications: they need SENS's Apple account. Our push server (`push.cusens.eu`, role `sygnal` in the servers' repository) is
  written and tested against a stand-in for Apple, and not running yet. Apple gets the IDs of the room and the message, never a
  text, a sender or a room's name. What the app needs once there is an account:
  - Ask Apple on the first day for the permission `com.apple.developer.usernotifications.filtering`, which can take weeks. Element's
    notification extension uses it to leave out a notification and to let calls ring. Signing fails while the permission is missing
    and the entitlement is still in `NSE/SupportingFiles/target.yml`.
  - `DEVELOPMENT_TEAM` in `SENS/override.yml`.
  - Try it with TestFlight. Our server only speaks to Apple's server for released apps, and a build straight from Xcode gets a token
    for the other one.
- The recovery key: Element Web doesn't store keys yet. Until it does, only this app gives SENS one, from a phone that is confirmed.

## Element's features that stay off

Tried on 24 December 2026 with the library of 26.12.2, Synapse 1.167.1 and Element Web 1.12.38. Try them again after each
Element release. Members can still switch on the first one under "Labs", where our text says what goes missing.

- Several photos in one message (`galleryEnabled`): on a computer the message looks empty. Members can already pick up to 10
  photos at once. Each goes out as its own message, which everyone sees.
- Asking to join a room (`knockingEnabled`): an administrator gets no notification and no unread mark for a request, and nobody can
  ask from a computer. More in the issue. Its switch is hidden in `LabsScreen.swift`, because it lets members open rooms to requests.
