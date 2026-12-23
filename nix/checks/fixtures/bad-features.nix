{
  # Unique host: the failure must come from `features`, not a duplicate.
  hosts = [ "bad-features" ];
  # Not a list: registration must fail naming this file.
  features = { };
}
