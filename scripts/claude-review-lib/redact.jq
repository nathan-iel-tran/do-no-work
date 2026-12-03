def secret_shape: "(?=[A-Za-z0-9_-]*[0-9])(?=[A-Za-z0-9_-]*[A-Z])(?=[A-Za-z0-9_-]*[a-z])[A-Za-z0-9_-]{36,}";

def redact:
  if type != "string" then .
  else
    gsub("sk-ant-[A-Za-z0-9_-]{8,}"; "[redacted]")
    | gsub("gh[pousr]_[A-Za-z0-9]{20,}"; "[redacted]")
    | gsub("github_pat_[A-Za-z0-9_]{20,}"; "[redacted]")
    | gsub("AKIA[0-9A-Z]{16}"; "[redacted]")
    | gsub("-----BEGIN [A-Z ]*PRIVATE" + " KEY-----"; "[redacted]")
    | gsub(secret_shape; "[redacted]")
  end;

def redact_finding: map_values(redact);
