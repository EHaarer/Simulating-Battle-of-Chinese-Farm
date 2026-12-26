# Experiments

`run_experiments.py` trains both sides and reruns the comparisons in `road results`. It needs NetLogo 6.4
and Python 3. Start with `smoke`, which takes under a minute:

    python3 run_experiments.py --netlogo /path/to/NetLogo-6.4.0-64/netlogo-headless.sh smoke --out out

Then use `compare` for the main comparison, or `learners` for the learning speed and openness test.
Use `tanks`, then `reply` with the same `--out` folder, for the test that rewards Egypt for keeping its tanks.
Each takes a few hours on 4 cores. Results land in a `.csv` file
in the `--out` folder. The tuned settings are at the top of the script.
