# Road results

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
