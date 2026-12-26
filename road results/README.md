# Road results

Newest first. Older versions are kept below, because their settings differ.

To rerun the retuned comparison: `python3 experiments/run_experiments.py --netlogo <netlogo-headless.sh> compare`.
That script is a tidied version of the ones used here, so expect the same picture rather than the same digits.

## Rewarding Egypt's commander for keeping its tanks

Question: can an adaptable Egypt protect both the road and its army? Until now its commander was rewarded only for
closing the roads. The new `tank-care` setting adds a penalty for lost tanks. At 1, losing all 136 costs as much as
Israel being supplied for the whole battle. Egypt's groups always obey in these tests, and other settings are the
retuned ones below. 4 learners and 32 battles per case. Rerun with `run_experiments.py tanks`, then `reply`.

Both sides training against each other as before, and the same Egypt trained against class-rules Israel:

| Egypt | Class rules: supplied | Class rules: Egyptian tanks lost | Two-layer Israel: supplied | Two-layer Israel: Egyptian tanks lost |
|---|---|---|---|---|
| Hold | 71% | 28 | 78% | 43 |
| Learned, `tank-care` 0 | 8% | 131 | 75% | 136 |
| Learned, `tank-care` 0.5 | 0% | 90 | 70% | 134 |
| Learned, `tank-care` 1 | 3% | 98 | 76% | 121 |
| Learned, `tank-care` 2 | 31% | 69 | 73% | 136 |

Against two-layer Israel, always holding would have scored better than what these commanders learned. So the learning
fell short there. In a second test the commander learned alone from zero for 120 battles, with groups that
always obey, against the two-layer Israel (from `tank-care` 0) kept frozen:

| Egypt | Supplied | Egyptian tanks lost |
|---|---|---|
| Hold | 78% | 43 |
| Commander alone, `tank-care` 0 | 66% | 135 |
| Commander alone, `tank-care` 1 | 78% | 52 |
| Commander alone, `tank-care` 2 | 78% | 42 |

- **Against class-rules Israel, caring a little about tanks helped on both counts.** `tank-care` 0.5 against 0: p = 0.029
  for both supply and tanks. It still lost far more tanks than holding.
- **Against two-layer Israel, no Egypt protected both.** A commander that cared about tanks learned to order "hold"
  all battle: in all 32 test battles at 2, and in 28 of 32 at 1. One that cared only about the road cut supply from 78% to
  66% (p = 0.029 against hold) and lost its army.
- Against two-layer Israel, holding all battle cost about 41 tanks. Nearly every battle with any other order in it cost
  all or almost all of them.

Caveats: p-values are permutation tests on 4 averages per case (0.029 is the smallest possible) and are not corrected.
Holding is cheap partly because of our own setting: troops in their starting ditches are 85% harder to hit
(`ditch-cover`), and that protection ends when they leave. Israel's commander has no such tank penalty. The
frozen Israel could not respond to the new Egypt.

Data: `battles, tank care.csv` and `battles, tank care, commander alone.csv`. Tables: `learned tables/tank care`.

## Learning speed and willingness to change

Question: can we say Israel won because it learned more flexibly than Egypt?

Both sides used two layers and learned at the same time, from zero, for 60 battles. Learning was then
switched off for 10 test battles. There were 4 repeats of every pairing. Each side's setting applies to both its
commander and its groups. Slow, medium and fast are 0.25, 1 and 3 times the usual learning rate. Low, medium
and high willingness to change are exploration rates of 2%, 10% and 30% while learning. Other settings are the
retuned ones below. Data: `battles, learners.csv`.

Share of the test battles Israel was supplied, by learning speed:

| | Israel slow | Israel medium | Israel fast |
|---|---|---|---|
| Egypt slow | 53% | 76% | 76% |
| Egypt medium | 56% | 73% | 78% |
| Egypt fast | 61% | 67% | 67% |

By willingness to change:

| | Israel low | Israel medium | Israel high |
|---|---|---|---|
| Egypt low | 56% | 56% | 73% |
| Egypt medium | 68% | 73% | 62% |
| Egypt high | 64% | 63% | 76% |

- **Israel's learning speed mattered.** Averaged over Egypt's settings, a slow Israel was supplied 57% of the
  time, medium 72% and fast 73%. Slow against fast: p = 0.010; slow against medium: p = 0.027.
- **Egypt's learning speed made no clear difference**: 68%, 69% and 65% from slow to fast (slow against fast: p = 0.58).
- **Willingness to change made no clear difference** for either side (all p above 0.4). Runs vary a lot, so
  a modest effect could be missed.
- When both sides had the same speed, Israel was still supplied 64% of the time. When Israel was faster it was
  76%, and when Egypt was faster 61%.

So a faster-learning Israel does better, but Israel does not need to be the faster learner to keep a road open.
In every other result in this folder both sides had identical learning settings, so those cannot show that
Israel learned more flexibly. This test also says nothing about how fast the real armies learned.

The p-values come from permutation tests on one average per run (12 against 12 runs), shuffled within the other
side's setting. They are not corrected: with 12 comparisons, a correction would lift the smallest to about
0.12, so treat the speed effect as likely, not proven. A slow learner also has only 60 battles to learn, so
part of its gap may be unfinished learning.

## Retuned with a learning Israel (current)

Settings: `starting-forces` historical, `israeli-accuracy` 14, `egyptian-accuracy` 2.2, `ditch-cover` 85,
`mine-share` 0.7, `commander-turn` 50, `learn-from` whole battle, `commander-goal` roads,
`group-goal` orders, `groups-can-follow?` on. Accuracy was chosen so that a two-layer Israel against an
Egypt on hold matches the first night.

Share of the battle Israel was supplied (16 to 32 battles per case):

| Egypt | Israel: class rules | Israel: two layers |
|---|---|---|
| Hold | 71% | 78% |
| Two layers, groups always obey | 3% | 74% |
| Two layers, groups obey half the time | 11% | 75% |
| Two layers, groups never have to obey | 23% | 75% |
| Random orders, groups always obey | 23% | 77% |
| Always block the roads | 0% | 80% |

The two-layer column uses the Israel trained against a learning Egypt. An Israel trained only against an
Egypt on hold reaches 82% against that Egypt.

Permutation tests on 4 averages per case (smallest possible p is 0.029, uncorrected): hold against
obedient learned Egypt, p = 0.029 with class-rules Israel and p = 0.34 with two-layer Israel; obedient
against free groups, p = 0.029 with class-rules Israel and p = 1.0 with two-layer Israel.

First night, two-layer Israel:

| | Real | Egypt on hold, when tuned | Egypt on hold, after retraining | Egypt two layers |
|---|---|---|---|---|
| Israeli tanks lost by 4 am, of 97 | 56 | 57 | 53 | 45 |
| Egyptian tanks lost, of 136 | 62 | 63 | 42 | 136 |

A learning Egypt loses nearly every tank partly because its commander is rewarded only for the roads, not
for saving its army.

`battles, retuned.csv` has every battle, with the case names explained below. Learned tables end in v4.

## Dug-in troops and the block order (earlier tuning)

Settings: `starting-forces` historical, `israeli-accuracy` 20, `egyptian-accuracy` 1.6, `ditch-cover` 85,
`mine-share` 0.7, `commander-turn` 50, `learn-from` whole battle, `commander-goal` roads.

Share of the battle Israel was supplied (32 battles per case, 16 to 20 for random orders and always block):

| Egypt | Israel: class rules | Israel: two layers |
|---|---|---|
| Hold | 74% | 79% |
| Two layers, groups always obey | 11% | 75% |
| Two layers, groups obey half the time | 31% | 83% |
| Two layers, groups never have to obey | not run | 85% |
| Random orders, groups always obey | 55% | 82% |
| Always block the roads | 0% | 82% |

In "Hold" against two layers, Israel was trained against a holding Egypt. In the other two-layer rows both
sides were trained against each other. Israel's groups obey half the time throughout.
The class-rules column for Hold and Always block comes from the earlier learning settings, which those
fixed plans don't use.

With the earlier commander learning (a new order every 10 ticks, scored one order at a time) Egypt
reached only 68% against class rules, no better than random orders, although always blocking gave 0%.

Which half of the learning fix matters? Israel on class rules, groups always obey, 32 battles each,
4 separate learners (share of the battle Israel was supplied):

| Orders last | Scored one order at a time | Scored on the whole battle |
|---|---|---|
| 10 ticks | 61% (41, 58, 70, 73) | 39% (68, 70, 11, 7) |
| 50 ticks | 25% (4, 29, 4, 61) | 11% (10, 0, 21, 13) |

Each half helps on average, but only the two together worked for all four learners.
The battles are in `battles, learning fix.csv`.

Does it help to reward the groups for the road (`group-goal` roads), or to let them choose to follow the
commander (`groups-can-follow?`)? Both sides got the same change. 24 battles per case, 32 for the earlier
version except its first row (24). Share of the battle Israel was supplied:

| Egypt's groups | Earlier learned version | Road reward | Can choose to follow | Both |
|---|---|---|---|---|
| Never have to obey, class-rules Israel | 66% | 67% | 33% | 28% |
| Obey half the time, class-rules Israel | 31% | 41% | 18% | 23% |
| Never have to obey, two-layer Israel | 85% | 86% | 84% | 82% |
| Obey half the time, two-layer Israel | 83% | 82% | 76% | 77% |
| Always obey, two-layer Israel | 75% | 79% | 69% | 73% |

Against the earlier version only the first row's 33% and 28% differ clearly (p = 0.029 each, uncorrected).
The battles are in `battles, group reward.csv`; learned tables ending A have the road reward, C the choice
to follow, B both.

Permutation tests on 4 averages per case (smallest possible p is 0.029, no correction for several tests):
hold against obedient learned Egypt, p = 0.029 with class-rules Israel and p = 0.31 with two-layer Israel;
always obey against never have to obey, two-layer Israel, p = 0.029; learned against random orders with
obedient groups, p = 0.029 with class-rules Israel and p = 0.17 with two-layer Israel.

Fit with Egypt on hold (32 battles): Israeli tanks lost by 4 am 51 (real 56), Egyptian tanks lost 55
(real 62), Israeli tanks left at noon 20 (real 27). Accuracy, cover and mines were set by hand to match
the first two and to keep the crossroads garrison alive, so none of these is an independent test.
Independent check that fails: with Egypt on hold, a road opens at about 10:30 pm and never closes again,
but Egypt closed Akavish on the morning of 16 October.

`battles, dug in.csv` has every battle. Case names: first letter Egypt (R hold, E learned), second Israel
(R class rules, I learned), then how often Egypt's groups obey. blk always block, att attack at tick 35,
rnd random, holdX hold against Israel trained on a learning Egypt, cross pairs learners that never met.
Tables ending v2 use the earlier commander learning, v3 the current one.

# Older version (no ditches, no block order)

Israel's real aim was to keep a road open to its bridgehead. These 384 battles score that directly.

**Supplied** means Israel holds at least half of the bridgehead area, and Tirtur or Akavish has fewer
than 5 Egyptian units within 10 patches (about 800 m). Both thresholds are choices, not measurements.

## Settings

`starting-forces` historical, `israeli-accuracy` 3, `egyptian-accuracy` 2, `mine-share` 1,
`commander-goal` roads, `obedience` 50 for learned groups and 100 for fixed plans, `israel-obedience` 50.
200 ticks stand for about 24 hours from 4 pm on 15 October 1973.

## Share of the battle Israel was supplied

| Egypt | Israel: class rules | Israel: two layers learned | Israel: two layers, random decisions |
|---|---|---|---|
| Hold | 51% | 77% | 63% |
| Two layers, learned | 0% | 69% | 55% |
| Two layers, random decisions | 2% | 70% | not run |
| Attack at tick 35 | 0% | 61% | not run |

The four cases without random decisions or attack at tick 35 have 32 battles each, the others 16 to 20.
Four separate learners were trained per learned case. Permutation tests compare the 4 averages per case,
so the smallest possible p-value is 0.029. No correction was made for running several tests.

- Hold against learned Egypt, Israel on class rules: p = 0.029
- Hold against learned Egypt, Israel learned: p = 0.057
- Learned against random Egypt, Israel learned: p = 0.857
- Learned against random Israel, Egypt on hold: p = 0.029

With mines at 0.3% or 2% (12 battles per case) the four main cases stay within 2 points of these figures.

## How well it matches the real battle

Accuracy was tuned with Egypt on hold, to Reshef's brigade losing 56 of 97 tanks by 4 am and Egypt
losing 62. Several settings fit equally well; the 27 tanks left at noon was used to choose between them.
See `battles.csv` for the model's losses. Not reproduced: Egypt's losses are too low, its garrison at the
Tirtur crossroads is wiped out far too early, and the road never closes again on the morning of 16 October.

## Files

- `battles.csv`: one row per battle
- `learned tables/`: E = Egypt trained against class-rules Israel, I = Israel trained against an Egypt on
  hold, X = both, trained in turns with the other side frozen. Load one with `load-learning`.
