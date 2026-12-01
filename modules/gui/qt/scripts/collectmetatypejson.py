import os
from pathlib import Path
import sys
import argparse
import subprocess

def mocJsonFromSource(source):
    # moc --output-json writes the json next to its output file
    if source.endswith('.moc.cpp') or source.endswith('.moc'):
        return source + '.json'
    return None

def collectInputs(jsondir, output, inputs):
    path = Path(jsondir).resolve()

    files = []
    for source in inputs:
        json = mocJsonFromSource(source)
        if json is None:
            continue
        resolved = Path(json).resolve()
        if path not in resolved.parents:
            continue
        if not resolved.exists():
            print(f"warning: missing moc json file '{json}', was moc run with --output-json?", file=sys.stderr)
            continue
        files.append(str(resolved))

    outputbasename = os.path.basename(output)
    return sorted(f for f in files if os.path.basename(f) != outputbasename)

def collectJson(mocpath, jsondir, output, inputs):
    files = collectInputs(jsondir, output, inputs)

    if not files:
        print(f"warning: no input files found under '{jsondir}', output {output} will be an empty json file", file=sys.stderr)
        Path(output).write_text("[]\n")
        return 0

    moc = [mocpath, "--collect-json", "-o", output, *files]

    try:
        result = subprocess.run(moc)
    except FileNotFoundError:
        print(f"error: could not run the provided moc with path {mocpath}", file=sys.stderr)
        return 1

    if result.returncode != 0:
        print(f"error: moc --collect-json failed with exit code {result.returncode} for output: {output} and input directory: {jsondir}", file=sys.stderr)

    return result.returncode

if __name__ == "__main__":
    parser = argparse.ArgumentParser(
        description='This program collects json through moc. The moc json files corresponding to the given moc outputs (*.moc.cpp, *.moc) located under the input directory are collected, excluding the ones that match the output file name. If input directory is not specified, the current directory is used.'
    )
    parser.add_argument("-o", "--output", help="output collected json file, if empty 'metatypes.moc.json' is used.")
    parser.add_argument("--moc", help="path for moc, if empty it will be sourced from the PATH.")
    parser.add_argument("--metatypejsondir", help="directory containing the *.moc*.json files to collect meta type info from.")
    parser.add_argument("--inputs", nargs='*', required=True, help="list of moc outputs (*.moc.cpp, *.moc); other files are ignored.")
    args = parser.parse_args()

    if not args.output:
        args.output = "metatypes.moc.json"

    if not args.metatypejsondir:
        args.metatypejsondir = "."

    if not args.moc:
        args.moc = "moc"

    #ensure outdir exists
    outdir = os.path.dirname(args.output)
    if outdir:
        os.makedirs(outdir, exist_ok=True)

    ret = collectJson(args.moc, args.metatypejsondir, args.output, args.inputs)
    sys.exit(ret)
