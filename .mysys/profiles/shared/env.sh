# shared env vars (merged across layers, last wins)
# Machine-specific paths belong in a host/<hostname>/env.sh overlay, not here.
export PIP_DEFAULT_TIMEOUT=300

# pandas
export PANDAS_DISPLAY_MAX_COLUMNS=None
export PANDAS_DISPLAY_WIDTH=None
export PANDAS_DISPLAY_MAX_COLWIDTH=None

# pytorch
export PYTORCH_MPS_HIGH_WATERMARK_RATIO=0.0

# poetry
export POETRY_NO_INTERACTION=1
export POETRY_VIRTUALENVS_IN_PROJECT=true
export POETRY_VIRTUALENVS_CREATE=true
export POETRY_CACHE_DIR=/tmp/poetry_cache

# common tool paths (customise per host in host/<hostname>/env.sh if needed)
export SYS_REQS_LINUX="bzip2 tar"
