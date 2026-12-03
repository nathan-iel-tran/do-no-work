def pem_begin: "-----BEGIN [A-Z ]*PRIVATE" + " KEY-----";
def pem_end: "-----END [A-Z ]*PRIVATE" + " KEY-----";
def secret_shape: "(?=[A-Za-z0-9+/=_-]*[0-9])(?=[A-Za-z0-9+/=_-]*[A-Z])(?=[A-Za-z0-9+/=_-]*[a-z])[A-Za-z0-9+/=_-]{36,}";

def redact_tokens:
  gsub("sk-ant-[A-Za-z0-9_-]{8,}"; "[redacted]")
  | gsub("gh[pousr]_[A-Za-z0-9]{20,}"; "[redacted]")
  | gsub("github_pat_[A-Za-z0-9_]{20,}"; "[redacted]")
  | gsub("AKIA[0-9A-Z]{16}"; "[redacted]")
  | gsub(pem_begin + "[\\s\\S]*?" + pem_end; "[redacted]")
  | gsub(pem_begin + "[\\s\\S]*"; "[redacted]");

def redact: if type == "string" then redact_tokens | gsub(secret_shape; "[redacted]") else . end;

def redact_path: if type == "string" then redact_tokens else . end;

def redact_finding:
  . as $f
  | map_values(redact)
  | if has("path") then .path = ($f.path | redact_path) else . end;
