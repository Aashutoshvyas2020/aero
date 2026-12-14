# Aero Vision

**Show the player where to put the phone. Let them play. Show one result they can check.**

## Product record

- [Player development brief](briefs/player-development.txt) — the five connected features. Reference images are not redistributed.
- [Original video research proposal](briefs/vision-proposal.txt) — source text, not promises about device speed or accuracy.
- [Build direction, verbatim](briefs/vision-direction.txt) — this supersedes the proposal's benchmark-first sequence. Build the drill experience first. No benchmark app, account, server, ads or paywall.

The camera is optional. Target the iPhone 16 family, including 16e, and newer iPhones running iOS 26 or later. Keep the current manual paths for other players. A newer phone must not earn extra points.

## Player flow

1. Choose a drill in Drills, Train or Training Combine. Show a picture of the actual drill, not camera settings.
2. Set a stationary rear camera outside the playing area in good light. Match the guides to real markings. Keep hands free for the start.
3. Record the attempt. Show one cue at a time. Let the player stop early. Analyze on the phone, without recording sound.
4. Show the proposed result alongside replay. Missing evidence means a correction or a retry, not a zero. Let the player correct a count or select frames. Never save automatically.
5. Keep the confirmed result, measurement version and original drill rules. Remove temporary footage. No video in backups, reports, analytics or training datasets.

## Measurement plan

| Drill | What the phone can see | What the player checks |
| --- | --- | --- |
| 10 m and 20 m sprints | A still start, forward movement and the hips crossing a marked finish | Actual distance, camera alignment and both frames. Fastest of three; keep video separate from hand and gate timing. |
| Both Foot Juggling | Foot contact candidates and changes in ball direction | Longest consecutive feet-only streak. A knee or bounce ends the streak. |
| Cone and weak-foot slaloms | Start, finish, ball and player movement | Six cones 2 m apart, correct route, foot and cone contacts. Two trials, 0.25 s per contact. |
| Wall passing with either foot | Rebounds inside a marked 1 m target | Stand 5 m away; confirm the required foot and hits out of 20. |
| Directional First Touch | Redirects toward two marked corners | Ten each way. Confirm each side; the lower score counts. |
| Target Shooting | Ball arriving in a selected goal zone | Ten shots from 16.4 m. Check actual goal-plane crossing, especially near the edges. |
| Long-Pass Target | Apparent landings relative to the marked rings | Ten passes from 30–40 yd. Verify each landing: 8, 4, 2 or 0. |
| One-Mile Time Trial | Departures and returns at one line | Measure 1,609 m independently. Set the number of returns. The camera cannot verify the unseen course. |

## Implementation decisions

- AVFoundation owns video and timestamps. Use the same upright coordinates for setup, replay, pose and ball tracks. Never time a sprint from callback speed or nominal frame rate.
- Use Apple Vision for body landmarks and a bundled, redistributable ball detector. Compare a player or ball crop with wider searches when the track is lost. A predicted point alone is not a touch.
- Keep detector output separate from drill rules. Single-camera geometry cannot prove depth, precise contact, distance, identity or compliance. Every number is a suggestion, not a verified match assessment.
- Save through the existing attempt and backup paths. Keep Combine trial counts and recovery, and compare compatible timing methods only. Player DNA, career milestones, weekly suggestions and reports consume the same confirmed records.
- Preserve MIT licensing for Aero. Model weights and notices retain their own terms. Free distribution does not remove license obligations.

## Before claiming accuracy

Use real phones and consented clips, including a 16e. Compare complete streaks and sets against independently counted results, and sprint events against synchronized reference timing with matching start rules. Include failed attempts, missed detections, occlusion, low light and long sessions. Report how often the app declines to score as well as how often it is right. The research proposal's accuracy targets are **not** measured results.

Camera movement, perspective and inconsistent starts can move a score substantially. [Apple's pose framing guidance](https://developer.apple.com/documentation/vision/detecting-human-body-poses-in-images), [camera capture](https://developer.apple.com/documentation/avfoundation/avcam-building-a-camera-app), [sprint timing research](https://doi.org/10.1080/17461391.2016.1249031) and [start procedure research](https://pubmed.ncbi.nlm.nih.gov/22233797/) inform the protocol. Match-camera [detection results](https://github.com/Thibault-GILLARD/box2boxcam-football-vision#results) do not measure drill accuracy.
