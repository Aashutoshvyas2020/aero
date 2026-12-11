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

**About ratings:** Benchmarks cover ages 16–17. Estimated overall rating is available for Central Midfielder only. Scores summarize logged practice, not match performance.

[MIT License](LICENSE) · [Support](https://aero9.netlify.app/support/)
