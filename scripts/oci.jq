def oci_records:
  [(.packages // {} | to_entries[] | .value.media = "application/vnd.conda.package.v1"),
   (.["packages.conda"] // {} | to_entries[] | .value.media = "application/vnd.conda.package.v2")]
  | map(.value + {file: .key});

def oci_name: .name | sub("^_"; "zzz_");

def oci_tag: "\(.version)-\(.build)" | gsub("\\+"; "__p__") | gsub("!"; "__e__") | gsub("="; "__eq__");
