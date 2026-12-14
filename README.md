<p align="center">
  <img src="docs/pitch.svg" alt="Aero’s tomato-red mark beside a curved shot on a charcoal soccer pitch" width="960">
</p>

<h1 align="center">Aero</h1>
<p align="center"><strong>Make every touch count.</strong></p>
<p align="center">A native soccer training log for iPhone.<br>Pick a drill, log your attempt, and see how your game changes over time.</p>
<p align="center"><a href="https://aero9.netlify.app/">Website</a> · <a href="#run-on-iphone">Run on iPhone</a> · <a href="LICENSE">MIT License</a></p>

---

### From the pitch to your pocket

| Pick a drill | Beat your best | Build momentum |
| --- | --- | --- |
| Follow illustrated setups for 11 drills covering passing, shooting, ball control, speed, weak foot, and fitness. | Log times, reps, or points. Compare personal bests and see eligible results on the attribute and overall rating graphs. | See training streaks and weekly activity. Set optional reminders and export a backup when you need one. |

Built with SwiftUI, Swift Charts, and SwiftData. This version works offline without an account. Your profile and training records stay on your device unless you export them.

### Plan your training

Choose practice days, see how they add up over 52 weeks, then try three drills with a ball and a wall. In **Train**, adjust your weekly schedule, equipment and time, or start a Training Combine to compare your results about a month apart.

On **Home**, Player DNA compares your mix of skills with playing styles. Pick one to guide training without changing your position or rating. A style match doesn’t mean professional ability. In **Progress**, Career Mode tracks records and goals, and Scout Report lets you share an assessment.

### Use the camera

On an iPhone 16, 16e or newer, pick a drill and choose **Use camera**. Stand the phone still, line up the guides and play. Review the clip and correct the result before saving. You can also use a video from Files or keep entering results by hand.

Aero Vision is experimental. It runs on the phone, not on a server. It cannot verify distance, which foot hit a hidden ball, or whether a ball crossed a target in depth. Use real field markings. Video sprint records stay separate from hand and electronic timing. Temporary clips never enter training backups.

[Read the measurement plan and original product briefs](docs/aero-vision.md). Aero’s code is MIT licensed. The bundled [RF-DETR Nano Core ML model](https://huggingface.co/pzoltowski/rfdetr-nano-fp16-coreml) uses the [Apache 2.0 license](App/Resources/Models/RFDETR-LICENSE.txt).

### Run on iPhone

Requires **Xcode 27** and an **iPhone or iPhone simulator running iOS 26 or later**. No backend or API keys are needed.

```sh
git clone https://github.com/Aashutoshvyas2020/aero.git
cd aero
open Aero.xcodeproj
```

Select the **Aero** scheme and an iPhone simulator, then press **Run**. For a physical iPhone, set up signing with your own development team.

### Explore the code

- [`App/Features`](App/Features): onboarding, drills, dashboards, and settings.
- [`App/Domain`](App/Domain): drill definitions, rating math, and training summaries.
- [`App/Data`](App/Data): SwiftData storage and backup handling.
- [`Tests`](Tests): checks for drill rules, ratings, training activity, and local storage.

**About ratings:** Train suggests drills for your current position, best fit, or weakest skills. Start a guided session or log drills separately. Complete all 11 assessments to compare 10 outfield roles on Home. Left and right share one estimate. Progress tracks scores over time. Central Midfielder weights fit an observed scoring sequence; other weights are estimates. Benchmarks come from ages 16–17 and aren’t adjusted for other ages. Scores describe practice, not defending or match performance.

[MIT License](LICENSE) · [Support](https://aero9.netlify.app/support/)
