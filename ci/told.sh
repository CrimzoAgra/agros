# shellcheck shell=bash
# Sourced by ci/report.sh and ci/alert.sh, CI's two issues: GitHub's API tried again, and the owner told without spam.
# again <command>...: tried up to three times (GitHub's API drops a call now and then); one that still fails says so,
# "$issue not brought up to date", and returns 1 (the job fails: the run shows it, and the Friday status says CI's last
# run failed; the next run tries again)
again() {
    local i
    for i in 1 2 3; do
        "$@" && return 0
        ((i == 3)) || sleep "${AGROS_RETRY_WAIT:-20}"
    done
    echo "::error::gh ${2:-} ${3:-} failed three times: ${issue:-CI} not brought up to date" >&2
    return 1
}
# told <issue's title and body>: the owner mentioned (GitHub notifies a mention whatever their watch settings) as a
# problem starts, then once a day at most while it lasts. When last: a comment in the body (unseen), "<!-- agros-told:<unix
# time> -->", which the issue's next body carries on ($told: the time to write there). Sets $tell ("@<owner> " or
# nothing) and $told. OWNER (else GITHUB_REPOSITORY_OWNER) who; AGROS_NOW the time (tests)
# shellcheck disable=SC2034  # (tell: the caller's)
told() {
    local owner=${OWNER:-${GITHUB_REPOSITORY_OWNER:-}} now
    now=$(date -u -d "${AGROS_NOW:-now}" +%s)
    told=$(sed -n 's/.*<!-- agros-told:\([0-9]*\) -->.*/\1/p' <<<"$1" | tail -n1) tell=''
    if [[ -n $owner ]] && { [[ -z $told ]] || ((now - told >= 86400)); }; then tell="@$owner " told=$now; fi
}
