#!/bin/bash
set -e -u -x

subid="$1"

mkdir -p "${PWD}/.git/tmp/wkdir"

mkdir -p "outputs"
singularity run \
    -B "${PWD}" \
    -B "/orcd/home/002/yibei/code_archives/license.txt":"/SGLR/FREESURFER_HOME/license.txt" \
    --userns \
    --no-home \
    --writable-tmpfs \
    "containers/.datalad/environments/freesurfer-nidm-bidsapp-0-1-0/image" \
        "${PWD}/sourcedata/BIDS" \
        "${PWD}/outputs" \
        participant \
        --fs-license-file /SGLR/FREESURFER_HOME/license.txt \
        --skip-bids-validation \
        --participant-label "${subid}"

cd outputs
7z a ../"${subid}_${subid}-0-1-0.zip" "${subid}"
cd ..
rm -rf outputs .git/tmp/wkdir
