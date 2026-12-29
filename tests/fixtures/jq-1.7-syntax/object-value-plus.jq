(select(.ok | not) | {code: "bad", text: "files: " + ([.files[].path] | join(", "))}),
(select(.ok) | {code: "good", text: "all " + (.n | tostring) + " passed"})
