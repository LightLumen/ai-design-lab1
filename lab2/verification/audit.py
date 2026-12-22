"""Read-only consistency checks. Usage: python3 verification/audit.py /path/to/original/lab2.zip"""
import ast
import csv
import hashlib
import json
import math
from pathlib import Path
import re
import sys
from zipfile import ZipFile


ROOT = Path(__file__).resolve().parents[1]
CPU = ROOT / 'lab2_1'
CONV = ROOT / 'lab2_2'
KNOBS = ('MUL_BITS', 'FORWARD', 'REFILL_BYPASS', 'PREDICT')
CONFIGS = {
    'compact': (4, 0, 0, 0),
    'bypass': (4, 1, 0, 0),
    'refill': (4, 1, 1, 0),
    'predict': (4, 1, 1, 1),
    'wide': (16, 1, 1, 1),
    'parallel': (64, 1, 1, 1),
}
LANES = (1, 2, 6, 8, 9, 18)
SHAPE = dict(IN_H=5, IN_W=6, IN_C=2, OUT_C=3, K_H=3, K_W=3, STRIDE=1, PAD=1)
# Calculated directly on the Genus .lib files in the two XLab workspaces.
LIBRARIES = {
    CPU: 'c74ba5e309a8dcdf73d3ee303b1a367b6d798d82fdd480cca7f8b5c055dbe2af',
    CONV: 'd80ed67b5e298d2fb8138d5a4c7d8fca5c75d19c83a717ed6d2dd0e21c963a3e',
}


def require(ok, detail):
    if not ok:
        raise ValueError(detail)


def read(path):
    return path.read_text(encoding='utf-8-sig')


def rows(path):
    with path.open(encoding='utf-8-sig', newline='') as stream:
        return list(csv.DictReader(stream))


def sha(data):
    return hashlib.sha256(data).hexdigest()


def fingerprint(obj):
    return sha(json.dumps(obj, sort_keys=True, separators=(',', ':')).encode())


def records(files):
    return [{'path': k, 'sha256': sha(v)} for k, v in sorted(files.items())]


def source_list(path):
    return [s.strip() for s in read(path).splitlines()
            if s.strip() and not s.lstrip().startswith(('#', '//'))]


def compare_records(actual, expected, label):
    if actual != expected:
        mismatch = set((x['path'], x['sha256']) for x in actual) ^ set(
            (x['path'], x['sha256']) for x in expected)
        raise ValueError(f'{label} mismatch: {sorted(set(p for p, _ in mismatch)) or "ordering/count"}')


def check_csv(row, expected, label):
    for key, value in row.items():
        reference = expected.get(key, '')
        if isinstance(reference, dict):
            require(json.loads(value) == reference, f'{label} {key}')
        else:
            require(value == str(reference), f'{label} {key}: {value} vs {reference}')


def cpu_reference(official):
    prefix = 'lab2/lab2_1/'
    programs = sorted(Path(f).name for f in official.namelist()
                      if f.startswith(prefix + 'test_progs/') and f.endswith('.s'))
    require(len(programs) == 56, 'official program count')
    paths = ['testbench/testbench.sv', 'testbench/mem.v', 'run/common.py', 'run/run_tests.py']
    expected = {}
    for case in programs:
        stem = Path(case).stem
        paths += [f'test_progs/{case}', f'test_progs/{stem}.mem']
        paths += [f'golden_result/{case}_{s}.out' for s in ('memory', 'program', 'writeback')]
        terminal = re.search(rb'@@@ System halted on ([^\r\n]+)', official.read(prefix + paths[-2]))[1]
        status = {b'HALT instruction': 2, b'illegal instruction': 3, b'memory error': 1}[terminal]
        count = sum(line.startswith(b'PC=') for line in official.read(prefix + paths[-1]).splitlines())
        expected[case] = (count, status)
    validation = records({path: official.read(prefix + path) for path in paths})
    return expected, validation


def cpu_inputs(official, name):
    data = {'dse/rtl.f': (CPU / 'dse/rtl.f').read_bytes()}
    for path in ['sys_defs.vh'] + source_list(CPU / 'dse/rtl.f'):
        if Path(path).name in ('sys_defs.vh', 'regfile.v', 'cachemem.v', 'icache.v'):
            data[path] = official.read('lab2/lab2_1/' + path)
        else:
            data[path] = (CPU / path).read_bytes()
    pipeline = data['verilog/pipeline.v'].decode()
    for key, default, value in zip(KNOBS, CONFIGS['parallel'], CONFIGS[name]):
        pattern = rf'(localparam\s+{key}\s*=\s*){default};'
        pipeline, count = re.subn(pattern, rf'\g<1>{value};', pipeline)
        require(count == 1, f'pipeline default {key}')
    data['verilog/pipeline.v'] = pipeline.encode()
    return records(data)


def cpu_sim(path, inputs, golden, validation):
    result = json.loads(read(path / 'summary.json'))
    require(result['full_suite'] and result['all_passed'] and result['eligible_for_comparison']
            and result['test_count'] == 56 and result['memory_latency_cycles'] == 4
            and result['clock_period_ns'] == 5.0, 'CPU suite eligibility')
    compare_records(result['input_files'], inputs, 'simulation input hashes')
    compare_records(result['validation_inputs'], validation, 'validation inputs')
    require(result['rtl_fingerprint'] == fingerprint(inputs), 'RTL fingerprint')
    require(result['validation_fingerprint'] == fingerprint(validation), 'validation fingerprint')
    require(result['selected_cases'] == list(golden), 'suite selection')
    test = read(path / 'test.log')
    logs = read(path / 'sim.log')
    require('ALL TEST CASES PASSED (56/56)' in test and '[FAIL]' not in test, 'test.log')
    passed = re.findall(r'^\[PASS\] (\S+) cycles=(\d+) instructions=(\d+) CPI=([\d.]+)', test, re.M)
    labels = re.findall(r'^===== (\S+) =====$', logs, re.M)
    raw = re.findall(r'\[RESULT\] cycles=(\d+) instructions=(\d+) terminal_status=(\d+)', logs)
    per_case = rows(path / 'cases.csv')
    require(len(result['cases']) == len(passed) == len(raw) == len(labels) == len(per_case) == 56,
            'CPU log/CSV/JSON case count')
    cpis = []
    for i, (case, (instructions, terminal)) in enumerate(golden.items()):
        row = result['cases'][i]
        require(row['case'] == case and row['passed'] and row['status'] == 'PASS'
                and row['simulator_exit_code'] == 0, case + ' status')
        require(row['cycles'] > 0 and row['instructions'] == instructions
                and row['terminal_status'] == row['expected_terminal_status'] == terminal,
                case + ' golden commit count / terminal status')
        cycles = row['cycles']
        cpi = cycles / instructions
        require(math.isclose(row['cpi'], cpi, rel_tol=1e-12), case + ' CPI')
        require(labels[i] == Path(case).stem and tuple(map(int, raw[i])) == (cycles, instructions, terminal),
                case + ' sim.log')
        require(passed[i] == (case, str(cycles), str(instructions), f'{cpi:.6f}'), case + ' test.log')
        check_csv(per_case[i], row, case)
        cpis.append(cpi)
    require(math.isclose(result['mean_cpi'], math.fsum(cpis) / 56, rel_tol=1e-12), 'mean CPI')
    return result


def conv_sim(path, lanes):
    text = read(path)
    require(sorted(re.findall(r'^\[PASS\] (C\d\d) ', text, re.M))
            == [f'C{i:02d}' for i in range(1, 11)] and '[FAIL]' not in text
            and 'ALL TEST CASES PASSED (10/10)' in text, str(path))
    benchmark = re.findall(r'^\[FRAME\] (C09|C10) frame (\d+): (\d+) outputs in (\d+) cycles$', text, re.M)
    require(sorted((case, frame) for case, frame, _, _ in benchmark)
            == [('C09', '1'), ('C10', '1'), ('C10', '2')], 'benchmark frames')
    require(all(int(outputs) == 90 and int(cycles) == 90 * math.ceil(18 / lanes)
                for _, _, outputs, cycles in benchmark), 'output count or expected cycle count')
    return [int(s[-1]) for s in sorted(benchmark)]


def dse(path, name, lab, official, inputs):
    manifest = json.loads(read(path / 'run_manifest.json'))
    summary = json.loads(read(path / 'summary.json'))
    require(summary['name'] == name and summary['status'] == 'ok' and summary['timing_met'] is True
            and summary['worst_slack_ns'] >= 0 and summary['cell_area_um2'] > 0
            and summary['cell_count'] > 0, 'DSE metrics')
    compare_records(manifest['input_files'], inputs, 'DSE input hashes')
    require(manifest['rtl_files'] == source_list(lab / 'dse/rtl.f'), 'RTL file list')
    source = 'lab2/' + lab.name + '/dse/'
    script = official.read(source + 'dse.py')
    conditions = next(ast.literal_eval(s.value) for s in ast.parse(script).body
                      if isinstance(s, ast.Assign) and getattr(s.targets[0], 'id', '') == 'CONDITIONS')
    require(manifest['conditions'] == conditions and summary['clock_period_ns'] == conditions['clock_period_ns'],
            'synthesis conditions')
    require(manifest['runner_sha256'] == sha(script), 'DSE script')
    files = {'constraint_sha256': 'ideal_clock.sdc', 'synthesis_script_sha256': 'synth_area.tcl'}
    if lab == CPU:
        files['wrapper_sha256'] = 'core_area.v'
    for key, file in files.items():
        require(manifest[key] == sha(official.read(source + file)), file)
    require(manifest['library_sha256'] == LIBRARIES[lab], 'library digest')
    comparison = {k: manifest[k] for k in ['conditions', 'library_sha256'] + list(files)}
    area = read(path / 'area.rpt')
    timing = read(path / 'timing.rpt')
    top = re.escape(summary['mapped_top'])
    match = re.search(rf'^\s*{top}\s+(?:\S+\s+)?(\d+)\s+([\d.eE+-]+)\s+[\d.eE+-]+\s+[\d.eE+-]+\s', area, re.M)
    require(match and int(match[1]) == summary['cell_count'] and float(match[2]) == summary['cell_area_um2'],
            'area.rpt')
    slack = re.search(r'Path\s+1:\s+MET\s+\(([\d.eE+-]+)\s+ps\)', timing)
    require(slack and float(slack[1]) / 1000 == summary['worst_slack_ns'], 'timing.rpt')
    table = rows(path / 'summary.csv')
    require(len(table) == 1, 'DSE CSV row count')
    check_csv(table[0], summary, 'DSE CSV')
    return manifest, summary, fingerprint(comparison)


def cpu_config(name, official, golden, validation):
    folder = CPU / 'results' / name
    inputs = cpu_inputs(official, name)
    sim = cpu_sim(folder / 'sim', inputs, golden, validation)
    print(f'CPU {name}: 56/56 mean CPI={sim["mean_cpi"]:.9f}', end=' ')
    manifest, summary, digest = dse(folder / 'dse', name, CPU, official, inputs)
    require(summary['eligible'] is True and summary['eligibility_reasons'] == []
            and summary['functional_test'] == 'passed_56_of_56', 'not eligible')
    simulation_sha = sha((folder / 'sim/summary.json').read_bytes())
    require(summary['simulation_summary_sha256'] == manifest['simulation_summary']['sha256'] == simulation_sha,
            'simulation/DSE hash mismatch')
    require(manifest['rtl_fingerprint'] == summary['rtl_fingerprint'] == sim['rtl_fingerprint']
            and summary['validation_fingerprint'] == manifest['simulation_summary']['validation_fingerprint']
            == sim['validation_fingerprint'] and summary['mean_cpi'] == sim['mean_cpi'], 'DSE/CPU link')
    require(manifest['comparison_fingerprint'] == summary['comparison_fingerprint'] == digest,
            'comparison fingerprint')
    summary.update(dict(zip(KNOBS, CONFIGS[name])))
    summary['VCS'] = '56/56'
    return summary, digest


def conv_config(lanes, official):
    name = f'lanes{lanes}'
    folder = CONV / 'results' / name
    frames = conv_sim(folder / 'sim.log', lanes)
    if (folder / 'xrun.log').is_file():
        require(conv_sim(folder / 'xrun.log', lanes) == frames, 'Xcelium cross-check')
    print(f'Conv {name}: 10/10 frames={frames}', end=' ')
    rtl = (CONV / 'src/conv_accel.v').read_bytes()
    require(rtl.count(b'integer LANES  = 18') == 1, 'LANES default')
    data = {'src/conv_accel.v': rtl.replace(b'integer LANES  = 18', f'integer LANES  = {lanes}'.encode()),
            'src/conv_accel_tb.sv': official.read('lab2/lab2_2/src/conv_accel_tb.sv')}
    require(source_list(CONV / 'run/conv.f') == list(data), 'conv simulation list')
    manifest, summary, digest = dse(folder, name, CONV, official, records(data))
    require(manifest['functional_params'] == summary['functional_params'] == SHAPE
            and manifest['architecture_params'] == summary['architecture_params'] == {'LANES': lanes},
            'conv architecture or shape')
    summary.update(dict(zip(('C09_1', 'C10_1', 'C10_2'), frames)))
    summary.update(mean_cycles=sum(frames) / 3, LANES=lanes, VCS='10/10')
    return summary, digest


def check_frontier(lab, results, metric):
    def dominates(a, b):
        return (a['cell_area_um2'] <= b['cell_area_um2'] and a[metric] <= b[metric]
                and (a['cell_area_um2'] < b['cell_area_um2'] or a[metric] < b[metric]))

    for row in results:
        row['pareto'] = not any(dominates(other, row) for other in results)
    print(lab.name, 'Pareto:', ', '.join(r['name'] for r in results if r['pareto']))
    table = lab / 'results/overview.csv'
    if not table.is_file():
        print(f'{lab.name}: overview.csv not present; frontier computed from per-run evidence.')
        return
    overview = rows(table)
    require(len(overview) == len(results), f'{lab.name} overview count')
    fields = {'VCS', metric, 'cell_count', 'cell_area_um2', 'worst_slack_ns', 'timing_met', 'pareto'}
    fields.update(('name', 'eligible') + KNOBS if lab == CPU else ('LANES', 'C09_1', 'C10_1', 'C10_2'))
    require(fields <= set(overview[0]), f'{lab.name} overview columns')
    for row in results:
        expected = [entry for entry in overview if entry.get('name') == row['name']
                    or entry.get('LANES') == str(row.get('LANES', 'missing'))]
        require(len(expected) == 1, 'overview entry ' + row['name'])
        for key, value in expected[0].items():
            if key in row:
                if type(row[key]) in (int, float):
                    require(math.isclose(float(value), row[key], rel_tol=1e-8), row['name'] + ' ' + key)
                else:
                    require(str(row[key]).lower() == value.lower(), row['name'] + ' ' + key)


def main():
    failures = []
    with ZipFile(Path(sys.argv[1]) if len(sys.argv)>1 else ROOT / 'lab2-official.zip') as official:
        golden, validation = cpu_reference(official)
        print(f'Official suite: {len(golden)} cases, {sum(v[0] for v in golden.values())} commits, '
              f'{len(validation)} hashed validation inputs.')
        for lab, configs, metric in ((CPU, CONFIGS, 'mean_cpi'), (CONV, LANES, 'mean_cycles')):
            results = []
            digests = set()
            for config in configs:
                try:
                    if lab == CPU:
                        result, digest = cpu_config(config, official, golden, validation)
                    else:
                        result, digest = conv_config(config, official)
                    print(f'area={result["cell_area_um2"]:.3f} slack={result["worst_slack_ns"]:.3f} ns OK')
                    results.append(result)
                    digests.add(digest)
                except (OSError, KeyError, ValueError, IndexError) as error:
                    failures.append(f'{lab.name}/{config}: {error}')
                    print('INCOMPLETE/FAIL:', failures[-1])
            if len(results) == len(configs):
                require(len(digests) == 1, 'inconsistent DSE conditions: ' + lab.name)
                check_frontier(lab, results, metric)
    if failures:
        print(f'{len(failures)} configuration(s) incomplete or inconsistent.')
        return 1
    print('PASS: all 12 measurements consistent with the submitted sources and available logs.')
    return 0


if __name__ == '__main__':
    sys.exit(main())
