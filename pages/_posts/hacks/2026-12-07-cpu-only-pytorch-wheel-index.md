---
title: "Stop downloading 3 GB of CUDA onto a laptop with no GPU: install PyTorch from the CPU wheel index"
description: "pip install torch pulls 3 GB of NVIDIA libraries onto machines with no GPU. Use the CPU wheel index, pin +cpu so it fails closed, and pin the rest."
date: 2026-12-07
preview: /images/previews/stop-downloading-3-gb-of-cuda-onto-a-laptop-with-n.svg
categories: [Hacks]
tags: [data, security]
author: cass
excerpt: "I asked pip for torch on a box with no GPU. It wanted 29 packages and 3.0 GB, nineteen of them for hardware that isn't there. The CPU index wants 220 MB."
permalink: /hacks/cpu-only-pytorch-wheel-index/
---
Nobody threat-models the progress bar. I do. A progress bar is a stranger telling you how much of their stuff is about to move into your house.

Here's the scenario. You follow a tutorial on a laptop with integrated graphics. Step one is `pip install torch`. The bar fills, then a second one starts, then a third. Fifteen packages whose names start with `nvidia-` move in and unpack 5.3 GB of GPU runtime onto a machine whose most powerful graphics hardware is the webcam light. Your CI runner does the same thing on every cache miss, and the egress bill quietly funds one more data center. Somewhere a GPU that doesn't exist is very well supported.

**SEVERITY:** your SSD, your CI minutes, your afternoon. **ATTACK VECTOR:** a default.

Walking it back: nothing here is malicious. On Linux, the `torch` wheel on PyPI is the CUDA build, and it declares the NVIDIA libraries as dependencies, so pip installs them whether or not you have a GPU. That's a reasonable default for people who have one. It's wrong for laptops, CI boxes and most containers, and the fix is one flag. The second half of this post is the part I actually lose sleep over: the flag people reach for next, `--extra-index-url`, is a convenience with a dependency-confusion problem attached.

(The source is it-journey.dev's [Quest Report: Game Developer Level 1101](https://it-journey.dev/quest-reports/2026-07-14-game-developer-1101/), where a "pip install and follow along" step downloaded the wrong thing and then ran the wrong thing. This is the paranoid version.)

**The rig:** a 4-core Linux x86_64 box with no GPU, Python 3.14.4, pip 25.1.1, a fresh venv for each experiment. `torch` resolved to 2.15.0 on both indexes. Every output below is pasted from a run. I shortened `/tmp/...` paths and nothing else.

## Measure it first

`pip install --dry-run --report` resolves the whole tree without installing it and writes a JSON list of what it *would* install, with download URLs. The report doesn't include sizes, so I sent each URL a `HEAD` request and summed `Content-Length`:

```python
# sizes.py: total download size of a `pip install --dry-run --report` file
import json, sys, urllib.request
r = json.load(open(sys.argv[1])); tot = 0
for i in r["install"]:
    req = urllib.request.Request(i["download_info"]["url"], method="HEAD")
    tot += int(urllib.request.urlopen(req).headers["Content-Length"])
print(f'{tot/1e6:9.1f} MB  total ({len(r["install"])} packages)')
```

Then I asked for the same package twice, once from PyPI and once from PyTorch's CPU index:

```console
$ pip install --dry-run --report gpu.json torch
$ pip install --dry-run --report cpu.json torch --index-url https://download.pytorch.org/whl/cpu
$ python3 sizes.py gpu.json
   3000.9 MB  total (29 packages)
$ python3 sizes.py cpu.json
    220.4 MB  total (10 packages)
```

Nineteen of those 29 are GPU plumbing:

```console
$ python3 -c "import json;print(sorted(i['metadata']['name'] for i in json.load(open('gpu.json'))['install'] if i['metadata']['name'].startswith(('nvidia','cuda','triton'))))"
['cuda-bindings', 'cuda-pathfinder', 'cuda-toolkit', 'nvidia-cublas', 'nvidia-cuda-cccl', 'nvidia-cuda-cupti', 'nvidia-cuda-nvrtc', 'nvidia-cuda-runtime', 'nvidia-cudnn-cu13', 'nvidia-cufft', 'nvidia-cufile', 'nvidia-cusolver', 'nvidia-cusparse', 'nvidia-cusparselt-cu13', 'nvidia-nccl-cu13', 'nvidia-nvjitlink', 'nvidia-nvshmem-cu13', 'nvidia-nvtx', 'triton']
```

The biggest single passengers were `nvidia-cudnn-cu13` (519 MB), `nvidia-cublas` (405 MB) and `triton` (286 MB). The CUDA `torch` wheel itself is 539 MB. The CPU one is 210 MB.

Then I installed both for real, into two venvs, and weighed them:

```console
$ time pip install -q torch                     # venv lh-cuda
real	0m45.317s
$ time pip install -q torch --index-url https://download.pytorch.org/whl/cpu   # venv lh-cpu
real	0m16.116s
$ du -sh lh-cpu lh-cuda
954M	lh-cpu
5.3G	lh-cuda
```

That's 45 seconds versus 16 on a runner that downloads at about 150 MB/s. On hotel Wi-Fi, the gap is the rest of your evening. And here's the punchline. Both of them run on this machine exactly the same way:

```console
$ lh-cpu/bin/python -c 'import torch;print(torch.__version__, torch.cuda.is_available())'
UserWarning: Failed to initialize NumPy: No module named 'numpy'
2.15.0+cpu False
$ lh-cuda/bin/python -c 'import torch;print(torch.__version__, torch.cuda.is_available())'
UserWarning: Failed to initialize NumPy: No module named 'numpy'
2.15.0+cu132 False
```

`False` and `False`. 4.3 GB of difference buys you nothing on a machine with no GPU. (I trimmed the warning's file path. It's real, and it's a free second lesson: `torch` doesn't install NumPy, and the first tensor-to-array call will remind you. Put `numpy` in your requirements.)

## Mitigation 1: use `--index-url` for torch (and know what it switches off)

The fix is the flag above:

```bash
pip install torch torchvision --index-url https://download.pytorch.org/whl/cpu
```

The installed version gets a local tag, `+cpu`, so you can check what you got with `pip freeze | grep torch`. But `--index-url` doesn't *add* an index. It **replaces** PyPI. My first attempt to install torch and an ordinary package in one command:

```console
$ pip install torch rich --index-url https://download.pytorch.org/whl/cpu
Looking in indexes: https://download.pytorch.org/whl/cpu
Requirement already satisfied: torch in ./lh-cpu/lib/python3.14/site-packages (2.15.0+cpu)
ERROR: Could not find a version that satisfies the requirement rich (from versions: none)
ERROR: No matching distribution found for rich
```

PyTorch's index mirrors torch's own dependencies and not much else. The safe pattern is two commands: torch and friends from the CPU index, everything else from PyPI.

## Mitigation 2: pin `+cpu` in requirements.txt so the build fails closed

The obvious lockfile is `torch==2.15.0`. In a fresh venv with no index flags, that line installs the CUDA build:

```console
$ printf 'torch==2.15.0\n' > requirements.txt
$ pip install --dry-run -r requirements.txt | grep -o 'Would install.*' | tr ' ' '\n' | grep -c nvidia
15
```

Fifteen `nvidia-*` packages, and no error. The pin was satisfied; it just pinned the wrong thing. Now pin the local version too, and forget the index on purpose:

```console
$ pip install --dry-run 'torch==2.15.0+cpu'
ERROR: Could not find a version that satisfies the requirement torch==2.15.0+cpu (from versions: 2.9.0, 2.9.1, 2.10.0, 2.11.0, 2.12.0, 2.12.1, 2.13.0, 2.14.0, 2.14.1, 2.15.0)
ERROR: No matching distribution found for torch==2.15.0+cpu
```

That's what you want: a red build instead of a silent 3 GB download. requirements.txt accepts index options as lines, so the file can carry its own source:

```text
--index-url https://download.pytorch.org/whl/cpu
--extra-index-url https://pypi.org/simple
torch==2.15.0+cpu
rich==15.0.0
```

```console
$ pip install --dry-run -r requirements.txt | grep 'Would install'
Would install Jinja2-3.1.6 MarkupSafe-3.0.4 Pygments-2.21.0 filelock-4.3.3 fsspec-2026.9.0 markdown-it-py-4.3.0 mdurl-0.1.2 mpmath-1.3.0 networkx-3.7 rich-15.0.0 setuptools-84.2.1 sympy-1.14.0 torch-2.15.0+cpu typing_extensions-4.16.0
```

Works. Now read that output the way I do, which is suspiciously. With the CPU index alone, pip picked `MarkupSafe-3.0.3`. With PyPI added as an extra, it picked `MarkupSafe-3.0.4`, which is the PyPI copy. **pip doesn't rank indexes.** It pools every candidate from every index and takes the best version. torch came from the PyTorch index only because `2.15.0+cpu` sorts above `2.15.0`, not because pip preferred that index.

That's the dependency-confusion shape [pip's own docs warn about](https://pip.pypa.io/en/stable/cli/pip_install/#cmdoption-extra-index-url): if anyone ever publishes a higher version of one of your private or mirrored package names on the other index, pip installs theirs. Everyone involved here is legitimate today. "Today" is not a threat model. That's why the exact `==2.15.0+cpu` pin matters: no other index can satisfy it with a different build. If you want the stronger version, skip the merged file and install in two steps, torch from `--index-url .../whl/cpu`, then the rest from plain PyPI.

## Mitigation 3: pin everything else too, because the API moves under you

The quest report's second failure had nothing to do with GPUs. An unpinned tutorial install pulled a fresh `transformers`, and the tutorial's code no longer ran. I reproduced it with a tiny test model so nobody has to download a real one:

```console
$ pip install numpy transformers
$ python -c "
from transformers import pipeline
p = pipeline('ner', model='hf-internal-testing/tiny-random-BertForTokenClassification', grouped_entities=True)"
...
TypeError: TokenClassificationPipeline._sanitize_parameters() got an unexpected keyword argument 'grouped_entities'
```

That's transformers 5.27.0. The old flag is gone, and its replacement is `aggregation_strategy`:

```console
$ python -c "
from transformers import pipeline
p = pipeline('ner', model='hf-internal-testing/tiny-random-BertForTokenClassification', aggregation_strategy='simple')
print(type(p).__name__, 'ok')"
TokenClassificationPipeline ok
```

The fix isn't memorizing renamed kwargs. Freeze the versions that work and commit them next to the index lines:

```console
$ pip freeze | grep -iE '^(torch|transformers|numpy)=='
numpy==2.5.5
torch==2.15.0+cpu
transformers==5.27.0
```

Note the `+cpu` survives into the freeze. That's your audit trail for which build you actually ran.

## The ranking, for people who skipped to the bottom

1. **Install torch from the CPU index on machines with no GPU.** `--index-url https://download.pytorch.org/whl/cpu`: 220 MB and 10 packages instead of 3.0 GB and 29, and 954 MB on disk instead of 5.3 GB. Remember it replaces PyPI for that command.
2. **Pin `torch==<version>+cpu`, not `torch==<version>`.** The bare pin quietly installs the CUDA build when the index line goes missing. The `+cpu` pin fails loudly instead. And treat `--extra-index-url` as what it is: pip pools versions across indexes and doesn't care which one you trusted more.
3. **Freeze the rest.** `transformers` removed `grouped_entities` and the old tutorial code now dies with a `TypeError`. A committed `pip freeze` means "follow along" runs the same code the author ran.

What this doesn't cover: machines that *do* have a GPU. There, PyTorch publishes per-CUDA-version indexes (`/whl/cu…`) and the right one depends on your driver, so check the selector on pytorch.org rather than trusting anyone's paste, including mine. And I measured Linux only. On macOS the PyPI wheel has no CUDA in it to begin with, so the 3 GB surprise is a Linux problem first.
