"""Rerun the training and the comparisons behind "road results".

    python3 run_experiments.py --netlogo /path/to/netlogo-headless.sh compare --out out
    python3 run_experiments.py --netlogo /path/to/netlogo-headless.sh learners --out out

compare   trains 4 learners per side, then fights the main comparison (current settings)
learners  every pairing of learning speeds, and of openness to change, learning from zero
tanks     what happens when Egypt's commander is also rewarded for keeping its tanks
reply     the same reward, but Egypt's commander learns alone against an Israel that no longer changes
          (run tanks first, into the same --out folder)
smoke     one 20-tick battle, to check that everything is installed

Needs NetLogo 6.4 and Python 3 (standard library only). It copies the model into --out and never
changes the original. Finished jobs are skipped, so an interrupted run can be restarted.
"""
import argparse
import concurrent.futures
import csv
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MODEL = ROOT / "CombinedVersion1.0 - 512 size.nlogo"
LEARNERS = (1, 2, 3, 4)

# The tuned settings. Every interface value that matters is set here, not read from the model.
SETTINGS = {
    "starting-forces": "historical", "israeli-accuracy": 14, "egyptian-accuracy": 2.2,
    "ditch-cover": 85, "mine-share": 0.7,
    "egypt-plan": "hold", "group-mode": "learned", "obedience": 100,
    "israel-mode": "class rules", "israel-obedience": 50,
    "commander-goal": "roads", "group-goal": "orders", "groups-can-follow?": True,
    "commander-turn": 50, "learn-from": "whole battle",
    "learning-side": "egyptian", "learn-commander?": False, "learn-groups?": False,
    "exploration": 0, "egypt-learning-speed": 1, "israel-learning-speed": 1,
    "egypt-openness": 1, "israel-openness": 1, "tank-care": 0,
    "unit-learning?": False, "stop-when-beaten?": False,
}

METRICS = {
    "supplied_ticks": "road-open-ticks",
    "israeli_tanks": "count israeli-tanks",
    "egyptian_tanks": "count egyptian-tanks",
    "israeli_infantry": 'count infantry with [team = "israeli"]',
    "egyptian_infantry": 'count infantry with [team = "egyptian"]',
    "israel_bridgehead_patches": 'count bridgehead-zone with [captured-by = "israeli"]',
    "israel_farm_patches": 'count chinese-farm-patches with [captured-by = "israeli"]',
    "egypt_farm_patches": 'count chinese-farm-patches with [captured-by = "egyptian"]',
    "israeli_tanks_lost_to_mines": "israeli-mine-losses",
}


def escape(text):
    return str(text).replace("&", "&amp;").replace("<", "&lt;").replace('"', "&quot;")


def value(v):
    if isinstance(v, bool):
        return str(v).lower()
    return escape(f'"{v}"') if isinstance(v, str) else v


class Runner:
    def __init__(self, netlogo, out, workers):
        self.netlogo, self.out, self.workers = netlogo, Path(out).resolve(), workers
        self.out.mkdir(parents=True, exist_ok=True)
        self.source = MODEL.read_text(encoding="utf-8")
        images = self.out / "Images"
        if not images.exists():
            images.symlink_to(ROOT / "Images")

    def table(self, name):
        return f'"{(self.out / (name + ".brain")).as_posix()}"'

    def run(self, name, settings, setup="setup", go="go", reps=1, steps=200, metrics=METRICS, code=""):
        """One headless NetLogo process. Returns the path of its results table."""
        done, table = self.out / f"{name}.done", self.out / f"{name}.csv"
        if done.exists():
            return table
        experiment = (
            f'<experiments><experiment name="x" repetitions="{reps}" runMetricsEveryStep="true">'
            f"<setup>{escape(setup)}</setup><go>{escape(go)}</go><timeLimit steps=\"{steps}\"/>"
            + "".join(f"<metric>{escape(m)}</metric>" for m in metrics.values())
            + "".join(f'<enumeratedValueSet variable="{k}"><value value="{value(v)}"/></enumeratedValueSet>'
                      for k, v in {**SETTINGS, **settings}.items())
            + "</experiment></experiments>")
        end = self.source.index("@#$#@#$#@")
        model = self.source[:end] + code + self.source[end:]
        model = re.sub(r"<experiments>.*?</experiments>", lambda _: experiment, model, flags=re.S)
        path, log = self.out / f"{name}.nlogo", self.out / f"{name}.log"
        path.write_text(model, encoding="utf-8")
        with open(log, "w") as f:
            process = subprocess.Popen(
                ["bash", self.netlogo, "--model", str(path), "--experiment", "x",
                 "--table", str(table), "--threads", "1"], stdout=f, stderr=subprocess.STDOUT)
            # Headless NetLogo can hang after an error instead of stopping
            while True:
                try:
                    code_out = process.wait(timeout=3)
                    break
                except subprocess.TimeoutExpired:
                    if re.search(r"Exception in|RuntimePrimitiveException", log.read_text(errors="ignore")):
                        subprocess.run(["pkill", "-f", str(path)])
                        process.kill()
                        code_out = 1
                        break
        if code_out or re.search(r"Exception in|RuntimePrimitiveException", log.read_text(errors="ignore")):
            raise RuntimeError(f"{name} failed, see {log}")
        done.touch()
        print("finished", name, flush=True)
        return table

    def procedure(self, name, settings, body):
        """Run a procedure once. Used for training, which saves its own tables."""
        return self.run(name, settings, "run-practice", "tick", steps=1, metrics={"one": "1"},
                        code=f"\nto run-practice\n{body}\nend\n")

    def together(self, jobs):
        with concurrent.futures.ThreadPoolExecutor(self.workers) as pool:
            return list(pool.map(lambda job: job(), jobs))


def battles(table, names=METRICS):
    """Yield {tick: {metric: value}} for each battle in a results table."""
    runs, header = {}, None
    with open(table, newline="") as f:
        for row in csv.reader(f):
            if row and row[0] == "[run number]":
                header = len(row)
            elif header and len(row) == header:
                n = len(names)
                runs.setdefault(row[0], {})[int(row[-n - 1])] = dict(zip(names, map(int, row[-n:])))
    yield from runs.values()


EGYPT = {"egypt-plan": "commander", "obedience": 50}
ISRAEL = {"israel-mode": "learned"}


def train(runner, i, care=0):
    """Each side alone (commander, then groups), then against each other in turns."""
    train_israel(runner, i)
    tag = f"_care{care}" if care else ""
    runner.procedure(f"train_E{i}{tag}", {**EGYPT, "obedience": 100, "tank-care": care}, f"""
  random-seed {i}51 forget-learning
  set learn-commander? true practise 60
  set learn-commander? false set learn-groups? true set obedience 50 practise 30
  save-learning {runner.table(f"E{i}{tag}")}""")
    runner.procedure(f"train_X{i}{tag}", {**EGYPT, **ISRAEL, "learn-commander?": True, "learn-groups?": True,
                                          "tank-care": care}, f"""
  random-seed {i}53
  load-learning {runner.table(f"I{i}")} let c israel-commander-q let g israel-group-q
  load-learning {runner.table(f"E{i}{tag}")} set israel-commander-q c set israel-group-q g
  repeat 4 [
    set learning-side "egyptian" practise-from 15 0.5
    set learning-side "israeli" practise-from 15 0.5
  ]
  save-learning {runner.table(f"X{i}{tag}")}""")


def train_israel(runner, i):
    runner.procedure(f"train_I{i}", {**ISRAEL, "israel-obedience": 100, "learning-side": "israeli"}, f"""
  random-seed {i}52 forget-learning
  set learn-commander? true practise 60
  set learn-commander? false set learn-groups? true set israel-obedience 50 practise 30
  save-learning {runner.table(f"I{i}")}""")


def compare(runner):
    runner.together([lambda i=i: train(runner, i) for i in LEARNERS])
    cases = {  # Egypt, Israel: (settings, learned tables, battles per learner)
        ("hold", "class rules"): ({}, None, 6),
        ("hold", "learned"): (ISRAEL, "I", 8),
        ("hold", "learned against a learning Egypt"): (ISRAEL, "X", 8),
        ("always block", "class rules"): ({"egypt-plan": "block the roads"}, None, 4),
        ("always block", "learned"): ({"egypt-plan": "block the roads", **ISRAEL}, "X", 5),
        ("random orders", "class rules"): ({"egypt-plan": "random commander"}, None, 4),
        ("random orders", "learned"): ({"egypt-plan": "random commander", **ISRAEL}, "X", 5),
    }
    for obey in (100, 50, 0):
        cases[f"learned, groups obey {obey}%", "class rules"] = ({**EGYPT, "obedience": obey}, "E", 6)
        cases[f"learned, groups obey {obey}%", "learned"] = ({**EGYPT, **ISRAEL, "obedience": obey}, "X", 8)
    jobs = [(case, i, k, *spec) for i in LEARNERS for k, (case, spec) in enumerate(cases.items())]

    def fight(case, i, k, settings, table, reps):
        load = f"load-learning {runner.table(table + str(i))} " if table else ""
        return runner.run(f"test_{k}_{i}", settings, load + "setup", reps=reps)

    tables = runner.together([lambda j=j: fight(*j) for j in jobs])
    with open(runner.out / "comparison.csv", "w", newline="") as f:
        out = csv.writer(f)
        out.writerow(["egypt", "israel", "learner", "israeli_tanks_lost_by_4am", *METRICS])
        for (case, i, *_), table in zip(jobs, tables):
            for b in battles(table):
                out.writerow([*case, i, 97 - b[104]["israeli_tanks"], *b[200].values()])


def learners(runner):
    speeds, openness = {"slow": 0.25, "medium": 1, "fast": 3}, {"low": 0.2, "medium": 1, "high": 3}
    cells = [("speed", a, b, x, y, 1, 1) for a, x in speeds.items() for b, y in speeds.items()]
    cells += [("openness", a, b, 1, 1, x, y) for a, x in openness.items() for b, y in openness.items()
              if (a, b) != ("medium", "medium")]
    jobs = [(rep, k, *cell) for rep in LEARNERS for k, cell in enumerate(cells)]

    def contest(rep, k, factor, a, b, egypt_speed, israel_speed, egypt_open, israel_open):
        name = f"learners_{factor}_{a}_{b}_{rep}"
        runner.procedure(name, {
            **EGYPT, **ISRAEL, "learning-side": "both", "learn-commander?": True, "learn-groups?": True,
            "exploration": 0.1, "egypt-learning-speed": egypt_speed, "israel-learning-speed": israel_speed,
            "egypt-openness": egypt_open, "israel-openness": israel_open}, f"""
  random-seed {rep * 1000 + k} forget-learning
  repeat 60 [
    setup repeat 200 [ go ]
    set israeli-farm-count count chinese-farm-patches with [captured-by = "israeli"]
    commanders-finish
    print (word "LEARN " road-open-ticks " " count israeli-tanks " " count egyptian-tanks)
  ]
  set learn-commander? false set learn-groups? false set exploration 0
  repeat 10 [
    setup repeat 200 [ go ]
    print (word "TEST " road-open-ticks " " count israeli-tanks " " count egyptian-tanks)
  ]""")
        return re.findall(r"^(LEARN|TEST) (\d+) (\d+) (\d+)", (runner.out / f"{name}.log").read_text(), re.M)

    results = runner.together([lambda j=j: contest(*j) for j in jobs])
    with open(runner.out / "learners.csv", "w", newline="") as f:
        out = csv.writer(f)
        out.writerow(["factor", "egypt", "israel", "repeat", "battle", "phase",
                      "supplied_ticks", "israeli_tanks", "egyptian_tanks"])
        for (rep, _, factor, a, b, *_), rows in zip(jobs, results):
            for n, (phase, *numbers) in enumerate(rows, 1):
                out.writerow([factor, a, b, rep, n, phase.lower(), *numbers])


TANK_NAMES = [*METRICS, "holds", "counterattacks", "bridgehead_attacks", "road_blocks"]


def tanks(runner):
    """Egypt's groups always obey, so the commander's choices show directly."""
    cares = (0, 0.5, 1, 2)
    runner.together([lambda i=i: train_israel(runner, i) for i in LEARNERS])
    runner.together([lambda i=i, c=c: train(runner, i, c) for i in LEARNERS for c in cares])
    cases = {("hold", "class rules"): ({}, None), ("hold", "learned"): (ISRAEL, "X{}")}
    for c in cares:
        tag = f"_care{c}" if c else ""
        cases[f"learned, tank-care {c}", "class rules"] = ({**EGYPT, "obedience": 100}, "E{}" + tag)
        cases[f"learned, tank-care {c}", "learned"] = ({**EGYPT, **ISRAEL, "obedience": 100}, "X{}" + tag)
    jobs = [(case, i, k, *spec) for i in LEARNERS for k, (case, spec) in enumerate(cases.items())]

    def fight(case, i, k, settings, table):
        load = f"load-learning {runner.table(table.format(i))} " if table else ""
        return runner.run(f"tanks_{k}_{i}", settings, load + "setup", reps=8,
                          metrics={**METRICS, **{f"order_{t}": f"item {t} orders-so-far" for t in range(4)}},
                          code=ORDERS)

    tables = runner.together([lambda j=j: fight(*j) for j in jobs])
    with open(runner.out / "tanks.csv", "w", newline="") as f:
        out = csv.writer(f)
        out.writerow(["egypt", "israel", "learner", *TANK_NAMES])
        for (case, i, *_), table in zip(jobs, tables):
            for b in battles(table, TANK_NAMES):
                out.writerow([*case, i, *b[200].values()])


def reply(runner):
    """Egypt's commander learns from zero, with obedient groups, against each trained Israel frozen."""
    jobs = [(i, c) for c in (2, 1, 0) for i in LEARNERS]
    settings = {**EGYPT, **ISRAEL, "obedience": 100}

    def learn_and_fight(i, care):
        name = f"R{i}_care{care}"
        runner.procedure(f"train_{name}", {**settings, "tank-care": care}, f"""
  random-seed {i}54 load-learning {runner.table(f"X{i}")}
  set commander-q n-values 54 [ [0 0 0 0] ]
  set learn-commander? true practise 120
  save-learning {runner.table(name)}""")
        return runner.run(f"reply_{i}_{care}", settings, f"load-learning {runner.table(name)} setup", reps=8,
                          metrics={**METRICS, **{f"order_{t}": f"item {t} orders-so-far" for t in range(4)}},
                          code=ORDERS)

    tables = runner.together([lambda j=j: learn_and_fight(*j) for j in jobs])
    with open(runner.out / "reply.csv", "w", newline="") as f:
        out = csv.writer(f)
        out.writerow(["egypt", "israel", "learner", *TANK_NAMES])
        for (i, care), table in zip(jobs, tables):
            for b in battles(table, TANK_NAMES):
                out.writerow([f"commander alone, tank-care {care}", "learned, frozen", i, *b[200].values()])


# How many times Egypt's commander has given each of its four orders in this battle
ORDERS = """
to-report orders-so-far
  report map [ o -> length filter [ given -> item 1 given = o ] egypt-orders-given ] [0 1 2 3]
end
"""


def smoke(runner):
    table = runner.run("smoke", {}, steps=20)
    print(next(battles(table))[20])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("what", choices=["compare", "learners", "tanks", "reply", "smoke"])
    parser.add_argument("--netlogo", required=True, help="path to netlogo-headless.sh")
    parser.add_argument("--out", default="experiment output")
    parser.add_argument("--workers", type=int, default=4)
    args = parser.parse_args()
    {"compare": compare, "learners": learners, "tanks": tanks, "reply": reply, "smoke": smoke}[args.what](
        Runner(args.netlogo, args.out, args.workers))
    sys.exit(0)
