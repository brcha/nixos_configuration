# Verdict on the CI jobs of one commit.
#
# Input: {runs: [{status}], jobs: [...]}, the jobs as the jobs API returns them, each with its
# check run's "annotations".
# Output, tab-separated, first rule that applies: "fail <name>" per failed job; "pending";
# "rerun <id> <name>" per job that never started; nothing when every job passed.
#
# The annotation is required: a job cancelled by hand while queued has no runner and no steps either.

def kind:
  if .status != "completed" then "pending"
  elif .conclusion | IN("success", "skipped") then "passed"
  elif .conclusion == "cancelled"
    and (.runner_id // 0) == 0
    and (.runner_name // "") == ""
    and .steps == []
    and any(.annotations[]; .message == "The job was not acquired by Runner of type hosted even after multiple attempts")
  then "never started"
  else "failed"
  end;

[.jobs[] | . + {kind: kind}] as $jobs
| [$jobs[] | select(.kind == "failed")] as $failed
| if $failed != [] then
    $failed[] | ["fail", .name]
  elif .runs == [] or $jobs == []
    or any(.runs[]; .status != "completed")
    or any($jobs[]; .kind == "pending") then
    ["pending"]
  else
    $jobs[] | select(.kind == "never started") | ["rerun", .id, .name]
  end
| @tsv
