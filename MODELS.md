# Models: state and architecture

As of 26 December 2026. The NetLogo model is described at commit `b6a2270` of `two-layer-learning`.

Two models of the 1973 Battle of the Chinese Farm are current: the NetLogo model in this repo and a
separate Python model. Four earlier Python models led up to them. The Python code is not in this repo.

## Where each model stands

| Model | Question it asks | State |
| --- | --- | --- |
| NetLogo battle model (this repo) | Does a flexible Egypt stop Israel keeping a road to its bridgehead open? | Current: retuned, with the main comparison and tests of learning speed and tank losses finished |
| Python territory model | Did rigid command cost Egypt ground? | Finished, including a two-layer version |
| Chinese Farm with ambushes (Python) | What changes when both sides can adapt and ambush? | Finished, earlier step |
| Chinese Farm battle (Python) | Does an adaptable Israel beat a fixed plan? | Finished, earlier step |
| Adaptable goals (Python) | Do soldiers who can change goals defend two hills better? | Finished, earlier step |
| Hold or run (Python) | Which rewards make soldiers hold a ridge? | Set aside: it measured desertion, which was the wrong question |

All 54 automated tests of the Python models passed on 26 December 2026. The NetLogo model has no
automated tests.

## The shared design: a commander over groups

Both current models can give each side two layers of learning, and either layer can also be fixed or
random. That makes it possible to ask how much a result comes from learning and how much from simply
being active.

This is the NetLogo version, with the current learning settings:

```mermaid
flowchart TD
    C["<b>Commander, one per side</b><br/>Gives the whole army one order<br/>Learns from the whole battle (Monte Carlo)"]
    G["<b>Groups of about 25 units</b><br/>Obey the order, or pick an action of their own<br/>Learn every 5 ticks (Q-learning)"]
    U["<b>Tanks and infantry</b><br/>Move and shoot every tick, as their group decides"]
    B["<b>Battlefield</b><br/>Ground held, roads open, mines, losses"]
    C --> G --> U --> B
    B -- "order carried out, kills and losses" --> G
    B -- "time Israel can supply its bridgehead" --> C
```

The two models share the idea but no code, and they differ in ways that matter when comparing results:

| | NetLogo | Python (`hier.py`) |
| --- | --- | --- |
| One agent | One tank or infantry figure | About ten tanks |
| Map | 512 × 512 patches, about 80 m each | Grid with 0.5 km squares and six named places |
| Time step | One tick, about 7 minutes | One turn, 15 minutes |
| Battle length | 200 ticks, about 24 hours | 76 turns (first half) or 116 (second half) |
| New order from the commander | Every 50 ticks in current runs, about 6 hours | Every 10 turns, 2.5 hours |
| New choice by a group | Every 5 ticks | Every 4 turns, 1 hour |
| Commander learns by | Monte Carlo in current runs, Q-learning optional | Monte Carlo |
| Groups learn by | Q-learning | Monte Carlo |
| Main score | Share of the battle in which Israel is supplied | Whether Israel ends holding the crossing with a road open |

Monte Carlo here means that every choice is scored on how the battle turned out afterwards. Q-learning
updates a choice after each step, using the reward so far plus the best value expected next.

## NetLogo battle model

The model is one file, `CombinedVersion1.0 - 512 size.nlogo`, for NetLogo 6.4.0. The current version is
on the branch `two-layer-learning`. It builds on the class project, whose original rules can still be
selected.

### What happens in one tick

1. The model counts who holds the farm and the bridgehead area.
2. When an order is due, each learning commander picks a new one (`commander-decides`,
   `israel-commander-decides`).
3. Every fifth tick, each group learns from its last choice and makes a new one (`squads-decide`).
4. All tanks and infantry move and shoot, in one random order (`squad-member-act`,
   `israeli-squad-member-act`).
5. Units capture the ground they stand on, and mines go off once and disappear.
6. The model records whether Israel is supplied (`israel-supplied?`). That means Israel holds at least
   half of the bridgehead area, and either the Tirtur or the Akavish road has fewer than 5 Egyptian units
   within 10 patches (about 800 m).

### What each layer decides

| | Commander | Group of about 25 |
| --- | --- | --- |
| Egypt's choices | Hold, counterattack, attack the bridgehead, block the roads | Stay, attack the nearest enemy, retake lost ground, fall back to a fort |
| Israel's choices | Hold, take the bridgehead, clear the roads | Stay, attack the nearest enemy, take bridgehead ground, fall back to its start |
| What it sees | Supplied or not, share of the bridgehead held, balance of forces, time | Current order, enemies nearby, ground to take nearby |
| Reward | Time Israel is supplied from the order to the end: good for Israel, bad for Egypt. Egypt can also be penalised for lost tanks (`tank-care`) | Carrying out the order, plus 0.2 per kill and minus 0.2 per loss |
| Learning step | 0.2 | 0.05, with future value weighted 0.9 |

All groups on a side share one table of learned values. The `obedience` settings give the chance that a
group must follow its order, so they measure how rigid an army is. In current runs, a group
that is free to choose may also choose to follow the order (`groups-can-follow?`). Another setting can
reward groups for the road instead (`group-goal`), but current runs leave it on orders.

The commander has both learning methods in the code, under `learn-from`. "Whole battle" is Monte Carlo
and is what current runs use. "Each order" is Q-learning, with a step of 0.1 and future value weighted
0.95.

### The original class rules

With `israel-mode` on "class rules" and `group-mode` on "scripts", units follow the class project's
scripts. Those units also have their own Q-learning, with exact map position as the situation. It starts
from nothing in every battle, and scripted moves often override it.

### Settings to reproduce the current results

The file opens with the class project's settings, so these must be changed before running:

| Setting | When the file opens | Current results |
| --- | --- | --- |
| `starting-forces` | class | historical (97 Israeli and 136 Egyptian tanks) |
| `israeli-accuracy` | 50% | 14% |
| `egyptian-accuracy` | 50% | 2.2% |
| `ditch-cover` | 0% | 85% |
| `mine-share` | 3% | 0.7% |
| `commander-turn` | 10 ticks | 50 ticks |
| `learn-from` | each order | whole battle |
| `groups-can-follow?` | off | on |
| `egypt-plan` | attack at tick 35 | commander, or a fixed plan to compare |
| `group-mode` | scripts | learned |
| `israel-mode` | class rules | class rules or learned |
| `israel-obedience` | 50% | 50% |
| `obedience` (Egypt) | 0% | 0%, 50% or 100%, depending on the case |
| `tank-care` | 0 | 0, or 0.5 to 2 in the tank-loss test |

[`experiments/run_experiments.py`](experiments/README.md) applies these settings itself and reruns the
comparisons. By hand, `practise 40` trains for 40 battles, and `save-learning` and `load-learning` store the learned tables.

### Results so far

This is the share of the battle in which Israel was supplied, so lower is better for Egypt:

| Egypt | Israel on class rules | Israel with two layers |
| --- | --- | --- |
| Hold | 71% | 78% |
| Two layers, groups always obey | 3% | 74% |
| Two layers, groups obey half the time | 11% | 75% |
| Two layers, groups never have to obey | 23% | 75% |
| Random orders, groups always obey | 23% | 77% |
| Always block the roads | 0% | 80% |

A learning Egypt beats a scripted Israel, but nothing tried so far reliably beats a learning Israel.
Against that Israel, it makes no clear difference how strictly Egypt's groups must obey. Each learned case
averages four separately trained learners. [`road results`](road%20results/README.md) has every battle, the
statistical tests and the results from earlier settings.

### Does the faster learner win?

This test asked whether Israel won because it learned more flexibly. Both sides learned from zero for 60
battles and were then tested with learning off. This is the share of the test battles in which Israel was
supplied, averaged over the other side's settings:

| What was varied | Low | Usual | High |
| --- | --- | --- | --- |
| Israel's learning speed | 57% | 72% | 73% |
| Egypt's learning speed | 68% | 69% | 65% |
| How often Israel tries something new | 63% | 64% | 71% |
| How often Egypt tries something new | 62% | 68% | 68% |

Learning speeds are 0.25, 1 and 3 times the usual rate. Trying something new means 2%, 10% or 30% of
decisions while learning.

A slow-learning Israel probably does worse. The other differences are not clear. Israel also kept a road
open 64% of the time when both sides learned at the same speed, so faster learning does not explain its
success. The Israeli speed effect has p = 0.010 before correcting for 12 comparisons, and about 0.12 after.

### Can Egypt protect both the road and its army?

The `tank-care` setting also penalises Egypt's commander for lost tanks. At 1, losing all 136 costs as much as
Israel being supplied for the whole battle. Egypt's groups always obey in these tests. Each result shows the
share of the battle in which Israel was supplied, then the Egyptian tanks lost:

| Egypt | Israel on class rules | Israel with two layers |
| --- | --- | --- |
| Hold | 71%, 28 tanks | 78%, 43 tanks |
| Learned, `tank-care` 0 | 8%, 131 tanks | 75%, 136 tanks |
| Learned, `tank-care` 0.5 | 0%, 90 tanks | 70%, 134 tanks |
| Learned, `tank-care` 1 | 3%, 98 tanks | 76%, 121 tanks |
| Learned, `tank-care` 2 | 31%, 69 tanks | 73%, 136 tanks |

Against a scripted Israel, caring a little about tanks helped Egypt on both counts. Against a learning Israel,
these commanders did not even learn that holding would have scored better for them.

So in a second test, the commander learned alone against a trained Israel that no longer changed:

| Egypt | Israel supplied | Egyptian tanks lost |
| --- | --- | --- |
| Hold | 78% | 43 |
| Commander alone, `tank-care` 0 | 66% | 135 |
| Commander alone, `tank-care` 1 | 78% | 52 |
| Commander alone, `tank-care` 2 | 78% | 42 |

No Egypt protected both. A commander that cared about tanks learned to hold for nearly every battle. One that
cared only about the road cut Israel's supply but lost its army.

To rerun these tests, use `tanks` and then `reply` in `experiments/run_experiments.py`, with the same output
folder.

## Python territory model

This model checks the same question independently.

| File | Role |
| --- | --- |
| `battle.py` | The battle, starting forces, orders and one-layer learning |
| `hier.py` | The two-layer version, built on `battle.py` |
| `experiment.py`, `experiment_hier.py` | Train and test every case |
| `analyse.py`, `analyse_hier.py` | Confidence intervals and permutation tests |
| `test_battle.py`, `test_hier.py` | 17 automated tests |

In the one-layer version, each unit chooses every hour between following orders and heading for one of six
places. A rigid Egypt instead holds its positions and sends three units to retake a place it has lost.

In the two-layer version, each commander has four strategies and each group of up to five units has five
actions, including following the order. A commander is scored on winning or losing the crossing, minus the
share of its own tanks lost. A group is scored on being where it was ordered, plus kills minus losses. With
both layers fixed, the battle is identical to the rigid one, and a test checks this.

Hit rates were fitted to real losses in the first half of the battle (15 to 16 October). The second half
(16 to 17 October) was kept out of training and tuning. Each case has 24 separately trained pairs of
armies.

This is how often Israel ended with the crossing and an open road, in the two-layer version:

| Battle | Israel | Rigid Egypt | Random Egypt | Learned Egypt |
| --- | --- | --- | --- | --- |
| First half | Historical plan | 17% | 12% | 4% |
| First half | Two layers, learned | 64% | 85% | 45% |
| Second half | Historical plan | 37% | 34% | 22% |
| Second half | Two layers, learned | 87% | 94% | 57% |

A learning Egypt stops the crossing more often in all four cases. Its effect on ground held is mixed: from
5 points worse to 15 points better against the historical plan, and within 3 points either way against a
learning Israel. The commander does the useful work, and learning groups without a learning commander
usually make Egypt worse off.

## Earlier Python models

Each is a small, separate program with a `battle.py` to read first and an `experiment.py` to rerun.

| Folder | How it works | Learning | Main result |
| --- | --- | --- | --- |
| `chinese-farm-ambush` | Ten-tank units on both sides follow orders, pick one of five places, or lie in ambush | Monte Carlo, Q-learning as a check | Israel succeeds in 32% of battles when both are rigid, 57% when only Israel adapts and 1% when both adapt |
| `chinese-farm` | Israeli units may change goal every hour, while Egypt follows a script | Monte Carlo and Q-learning compared | Starting from the historical plan, adaptable armies succeed in 60% of battles with Monte Carlo, against 33% for the fixed plan |
| `adaptable-goals` | Ten soldiers defend two hills and may switch between them | Monte Carlo | When the enemy may swing to the other hill, success rises from 54% to 90% (goals reviewed every 5 turns) |
| `hold-or-run` | Ten soldiers each learn to advance, hold or fall back | Q-learning | With no punishment for leaving, soldiers left unless holding the ridge was their only reward |

## Known limits

**NetLogo model**

- **The fit to history is not independent.** Accuracy, ditch cover and mines were set by hand to match real
  losses on the first night, with Egypt on hold.
- **A learning Egypt loses far too many tanks.** It loses nearly all 136 when its groups must obey, against
  62 in reality. By default its commander is rewarded only for the roads, not for saving the army.
- **Holding is cheap partly because of our own setting.** Troops in their starting ditches are 85% harder to hit
  (`ditch-cover`), and they lose that protection when they leave. This favours holding in the tank-loss test.
- **The tank penalty is one-sided.** Israel's commander has no such penalty.
- **One check fails.** With Egypt on hold, a road opens before midnight and stays open for the whole second
  half of the battle. In reality Egypt closed Akavish on the morning of 16 October.
- **Evidence is thin.** With four learners per case, the smallest possible p-value is 0.029, and no
  correction was made for running several tests.
- **Rerunning gives a similar picture, not identical numbers.** The rerun script is a tidied version of the
  ones that produced these results.
- **Some old settings do nothing.** Setup overwrites `e-alpha`, `e-gamma` and `e-epsilon`, so the class
  project's parameter sweep never varied them.
- **`main` and the 1024-size file still have the mine bug.** Mines there never disappear after exploding.
  The 512-size file on `two-layer-learning` is fixed.

**Python territory model**

- **Results depend on the group reward.** When groups were scored on the battle's result instead, Israel
  succeeded less often in all four cases (8 pairs of armies per case).
- **Losses in the second half are off.** Israel really lost 40 tanks and Egypt 222. A rigid Egypt against
  Israel's historical plan gives 51 and 187.
- **Starting positions are partly our reading.** Tank totals come from the
  [US Army battle database](https://github.com/jrnold/CDB90), but how they split between places does not.
