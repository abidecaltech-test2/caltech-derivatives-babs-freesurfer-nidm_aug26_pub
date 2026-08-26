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


# Where the analysis folder is:
path_check_setup="/orcd/data/satra/002/datasets/simple2_datalad/study-ABIDE/site-Caltech/derivatives/babs-freesurfer-nidm_aug26/code/check_setup"

# Fail whenever something is fishy, use -x to get verbose logfiles:
set -e -u -x

# NOTE: There is no input argument for this bash file.

# Change to a temporary directory
cd "/orcd/scratch/bcs/001/yibei//freesurfer-nidm_compute_aug26"

# Call `test_job.py`:
# get which python:
echo '# Call `test_job.py`:'
which_python=$(which python)
current_pwd=${PWD}
# call `test_job.py`:
echo 'Calling `test_job.py`...'
"${which_python}" "/orcd/data/satra/002/datasets/simple2_datalad/study-ABIDE/site-Caltech/derivatives/babs-freesurfer-nidm_aug26/code/check_setup/test_job.py" --path-workspace "${PWD}" --path-check-setup "/orcd/data/satra/002/datasets/simple2_datalad/study-ABIDE/site-Caltech/derivatives/babs-freesurfer-nidm_aug26/code/check_setup"

echo SUCCESS