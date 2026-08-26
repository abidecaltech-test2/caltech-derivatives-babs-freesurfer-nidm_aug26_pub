#!/bin/bash
#SBATCH --partition=mit_normal
#SBATCH --cpus-per-task=8
#SBATCH --mem=32G
#SBATCH --time=06:00:00
#SBATCH --job-name=fs-nidm_bidsapp_aug26


# shellcheck disable=SC1091
source ~/.bashrc
micromamba activate babs
module load apptainer


# Fail whenever something is fishy, use -x to get verbose logfiles:
set -e -u -x

# Inputs of the bash script:
dssource="$1"	# i.e., `input_ria`
pushgitremote="$2"	# i.e., `output_ria`
SUBJECT_CSV="$3"

subject_row=$(head -n $((SLURM_ARRAY_TASK_ID + 1)) "${SUBJECT_CSV}" | tail -n 1)
subid=$(echo "$subject_row" | python -c "import sys, re; pattern = r'sub-[a-zA-Z0-9]+(?=,|$)'; matches = re.findall(pattern, sys.stdin.read()); print(matches[0] if len(matches) == 1 else 'ERROR')")

# Change to a temporary directory
cd "/orcd/scratch/bcs/001/yibei//freesurfer-nidm_compute_aug26"
JOB_SCRATCH_DIR="$(pwd)"

# Setup: ---------------------------------------------------------------
# set up the branch:
echo '# Branch name (also used as temporary directory):'
BRANCH="job-${SLURM_ARRAY_JOB_ID}-${SLURM_ARRAY_TASK_ID}-${subid}"

cleanup() {
  set +e
  if [ -d "${JOB_SCRATCH_DIR:?}/${BRANCH:?}/ds" ]; then
    cd "${JOB_SCRATCH_DIR:?}/${BRANCH:?}/ds" 2>/dev/null || true
    datalad drop -r . --reckless availability --reckless modification >/dev/null 2>&1 || true
    git annex dead here >/dev/null 2>&1 || true
  fi
  cd "${JOB_SCRATCH_DIR:?}" 2>/dev/null || true
  rm -rf "${JOB_SCRATCH_DIR:?}/${BRANCH:?}" >/dev/null 2>&1 || true
}
trap cleanup EXIT

mkdir "${BRANCH}"
cd "${BRANCH}"

# datalad clone the input ria:
echo '# Clone the data from input RIA:'
datalad clone "${dssource}" ds -- --no-checkout
cd ds

# set up the result deposition:
echo '# Register output RIA as remote for result deposition:'
git remote add outputstore "${pushgitremote}"

# set up a new branch:
echo "# Create a new branch for this job's results:"
git checkout -b "${BRANCH}"

# always use sparse-checkout, print error when not available
if ! git sparse-checkout init --cone; then
    echo "ERROR: git sparse-checkout is not available (or failed to initialize) on this system." 1>&2
    exit 1
fi

git sparse-checkout set \
  code \
  containers \
  sourcedata/BIDS \
  sourcedata/NIDM
git checkout -f

# Start of the application-specific code: ------------------------------

# pull down only needed session path and explicit dataset-level metadata:
echo "# Pull down the input session but don't retrieve data contents:"

# resolve_tier lists the files of ONE directory tier of an input subdataset.
# git ls-tree reads the committed tree (independent of sparse/checkout state) and is
# non-recursive, so it is anchored to the named tier and never descends into other
# subjects. In valid BIDS no data files sit at the dataset root or directly under
# sub-XX/, so every blob at those tiers is BIDS-inherited metadata (task/modality
# .json sidecars, participants/sessions .tsv, .bval/.bvec, ...). We resolve to literal
# paths because `datalad get`/`git sparse-checkout` cannot take a glob.
resolve_tier() {  # $1 = subdataset path, $2 = tier dir relative to its root ('' = root)
  git -C "$1" ls-tree HEAD ${2:+"$2/"} 2>/dev/null | awk '$2 == "blob" { sub(/^[^\t]*\t/, ""); print }'
}

DATALAD_INPUTS=()
datalad get -n "sourcedata/BIDS/${subid}"

# BIDS inheritance: pull metadata from the tiers ABOVE this job's checkout -- the
# dataset root always, plus the subject tier (sub-XX/) for session-level jobs, whose
# sub-XX/ses-YY checkout would otherwise miss files sitting directly under sub-XX/.
inherited=()
while IFS= read -r _f; do inherited+=( "$_f" ); done < <(resolve_tier "sourcedata/BIDS" "")
for rel in ${inherited[@]+"${inherited[@]}"}; do
  echo "# Getting inherited metadata: sourcedata/BIDS/${rel}"
  datalad get -n "sourcedata/BIDS/${rel}"
  DATALAD_INPUTS+=( -i "sourcedata/BIDS/${rel}" )
done

# Restrict this subdataset to the subject/session subtree + inherited metadata + any
# explicit common_paths, so BIDS apps that index the dataset (e.g. pybids BIDSLayout)
# don't read other subjects' files, which may not be retrieved.
if [ -d "sourcedata/BIDS/.git" ]; then
  sparse=( "${subid}" )
  sparse+=( ${inherited[@]+"${inherited[@]}"} )
  ( cd "sourcedata/BIDS" && \
    git sparse-checkout init --no-cone 2>/dev/null && \
    printf '%s\n' "${sparse[@]}" | git sparse-checkout set --stdin 2>/dev/null ) || true
fi
datalad get -n "sourcedata/NIDM/${subid}"

# BIDS inheritance: pull metadata from the tiers ABOVE this job's checkout -- the
# dataset root always, plus the subject tier (sub-XX/) for session-level jobs, whose
# sub-XX/ses-YY checkout would otherwise miss files sitting directly under sub-XX/.
inherited=()
while IFS= read -r _f; do inherited+=( "$_f" ); done < <(resolve_tier "sourcedata/NIDM" "")
for rel in ${inherited[@]+"${inherited[@]}"}; do
  echo "# Getting inherited metadata: sourcedata/NIDM/${rel}"
  datalad get -n "sourcedata/NIDM/${rel}"
  DATALAD_INPUTS+=( -i "sourcedata/NIDM/${rel}" )
done

# Restrict this subdataset to the subject/session subtree + inherited metadata + any
# explicit common_paths, so BIDS apps that index the dataset (e.g. pybids BIDSLayout)
# don't read other subjects' files, which may not be retrieved.
if [ -d "sourcedata/NIDM/.git" ]; then
  sparse=( "${subid}" )
  sparse+=( ${inherited[@]+"${inherited[@]}"} )
  ( cd "sourcedata/NIDM" && \
    git sparse-checkout init --no-cone 2>/dev/null && \
    printf '%s\n' "${sparse[@]}" | git sparse-checkout set --stdin 2>/dev/null ) || true
fi

# shellcheck disable=SC1091


# Link shared container image(s) so each job does not re-clone the same image.
CONTAINER_IMAGE_PATHS=(
  "containers/.datalad/environments/freesurfer-nidm-bidsapp-0-1-0/image"
)

for CONTAINER_JOB in "${CONTAINER_IMAGE_PATHS[@]}"; do
  CONTAINER_SHARED="/orcd/data/satra/002/datasets/simple2_datalad/study-ABIDE/site-Caltech/derivatives/babs-freesurfer-nidm_aug26/${CONTAINER_JOB}"

  if [ ! -e "${CONTAINER_SHARED}" ] && [ ! -L "${CONTAINER_SHARED}" ]; then
    echo "ERROR: shared container image not found at ${CONTAINER_SHARED}" >&2
    exit 1
  fi

  mkdir -p "$(dirname "${CONTAINER_JOB}")"
  rm -f "${CONTAINER_JOB}"
  ln -s "${CONTAINER_SHARED}" "${CONTAINER_JOB}" || exit 1

  if [ ! -L "${CONTAINER_JOB}" ]; then
    echo "ERROR: failed to create symlink ${CONTAINER_JOB}" >&2
    exit 1
  fi
done

# datalad run:
datalad run \
	-i "code/freesurfer-nidm-bidsapp-0-1-0_zip.sh" \
	-i "sourcedata/BIDS/${subid}" \
	-i "sourcedata/NIDM/${subid}" \
	${DATALAD_INPUTS[@]+"${DATALAD_INPUTS[@]}"} \
	-i "containers/.datalad/environments/freesurfer-nidm-bidsapp-0-1-0/image" \
	--expand inputs \
	--explicit \
	-o "${subid}_${subid}-0-1-0.zip" \
	-m "freesurfer-nidm-bidsapp-0-1-0 ${subid}" \
    "bash ./code/freesurfer-nidm-bidsapp-0-1-0_zip.sh ${subid} "

# Finish up:
# push result file content to output RIA storage:
echo '# Push result file content to output RIA storage:'
datalad push --to output-storage

# push the output branch:
echo '# Push the branch with provenance records:'
# DSLOCKFILE set by sbatch --export= in container.py
# shellcheck disable=SC2154
flock "${DSLOCKFILE}" git push outputstore "${BRANCH}"

echo SUCCESS