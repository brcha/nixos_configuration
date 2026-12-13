{ lib, config, ... }:

let
  secret = name: "$(cat ${config.sops.secrets.${name}.path})";
in
{
  config = lib.mkIf config.my.dev.trackers {
    sops.secrets = {
      jira-site = { };
      jira-email = { };
      jira-api-token = { };
      youtrack-url = { };
      youtrack-token = { };
    };

    # Projects outside this flake read these variables, so their names stay stable
    home.sessionVariables = {
      JIRA_SITE = secret "jira-site";
      JIRA_EMAIL = secret "jira-email";
      JIRA_API_TOKEN = secret "jira-api-token";
      YOUTRACK_URL = secret "youtrack-url";
      YOUTRACK_TOKEN = secret "youtrack-token";
    };
  };
}
