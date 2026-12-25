# Two-layer learning results

`battles.csv` has one row per test battle at tick 200. Learning was off during these battles.
There are 30 battles per version, or 12 for the versions using the original unit scripts.
`farm_israel_average_pct` is the share of the farm Israel held, averaged over ticks 1 to 200.

All versions ran with `unit-learning?` off and `stop-when-beaten?` off, so every battle lasted 200 ticks.

`learned tables` holds what each learner knew after practice. Load one with
`load-learning "path"` and then press setup.

- `C1` to `C3`: commander, 80 practice battles each, groups following orders strictly
- `B1` to `B3`: the same commanders, plus groups after 40 more battles
- `G1` to `G3`: groups with no commander, 40 battles each
