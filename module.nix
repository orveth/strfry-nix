{ config, lib, pkgs, ... }:

with lib;

let
  cfg = config.services.strfry;
  
  # Generate strfry config file
  configFile = pkgs.writeText "strfry.conf" ''
    ##
    ## strfry relay configuration
    ##

    # Data directory for LMDB
    db = "${cfg.dataDir}"

    dbParams {
        # Maximum LMDB database size (bytes)
        maxreaders = 256
        mapsize = ${toString cfg.dbSize}
    }

    events {
        # Maximum size of normalised JSON event (bytes)
        maxEventSize = ${toString cfg.events.maxEventSize}

        # Reject events that claim to be created in the future
        rejectEventsNewerThanSeconds = ${toString cfg.events.rejectEventsNewerThanSeconds}

        # Reject events that are too old
        rejectEventsOlderThanSeconds = ${toString cfg.events.rejectEventsOlderThanSeconds}

        # Maximum number of tags allowed
        maxNumTags = ${toString cfg.events.maxNumTags}

        # Maximum size of a tag
        maxTagValSize = ${toString cfg.events.maxTagValSize}
    }

    relay {
        # Interface to bind to (use 0.0.0.0 for external access)
        bind = "${cfg.bind}"
        port = ${toString cfg.port}

        # Set to x-real-ip, x-forwarded-for, or cf-connecting-ip for reverse proxies
        realIpHeader = "${cfg.realIpHeader}"

        info {
            name = "${cfg.info.name}"
            description = "${cfg.info.description}"
            ${optionalString (cfg.info.pubkey != "") ''pubkey = "${cfg.info.pubkey}"''}
            ${optionalString (cfg.info.contact != "") ''contact = "${cfg.info.contact}"''}
        }

        # Maximum number of subscriptions per connection
        maxWebsocketPayloadSize = 131072
        autoPingSeconds = 55
        enableTcpKeepalive = ${if cfg.enableTcpKeepalive then "true" else "false"}

        # Sync settings
        negentropy {
            enabled = true
            maxSyncEvents = 1000000
        }
    }

    ${optionalString (cfg.extraConfig != "") cfg.extraConfig}
  '';

  routerConfigFile = if cfg.router.configFile != null
    then cfg.router.configFile
    else pkgs.writeText "strfry-router.conf" cfg.router.config;

in {
  options.services.strfry = {
    enable = mkEnableOption "strfry Nostr relay";

    package = mkOption {
      type = types.package;
      default = pkgs.strfry;
      defaultText = literalExpression "pkgs.strfry";
      description = "The strfry package to use.";
    };

    dataDir = mkOption {
      type = types.str;
      default = "/var/lib/strfry";
      description = "Directory where strfry stores its data.";
    };

    dbSize = mkOption {
      type = types.int;
      default = 10737418240;  # 10GB
      description = "Maximum LMDB database size in bytes.";
    };

    bind = mkOption {
      type = types.str;
      default = "127.0.0.1";
      description = "Interface to bind to.";
    };

    port = mkOption {
      type = types.port;
      default = 7777;
      description = "Port to listen on.";
    };

    realIpHeader = mkOption {
      type = types.str;
      default = "";
      description = "HTTP header to use for real IP (for reverse proxy setups).";
    };

    enableTcpKeepalive = mkOption {
      type = types.bool;
      default = false;
      description = "Enable TCP keep-alive to detect dropped connections.";
    };

    user = mkOption {
      type = types.str;
      default = "strfry";
      description = "User account under which strfry runs.";
    };

    group = mkOption {
      type = types.str;
      default = "strfry";
      description = "Group under which strfry runs.";
    };

    info = {
      name = mkOption {
        type = types.str;
        default = "strfry relay";
        description = "Relay name (NIP-11).";
      };

      description = mkOption {
        type = types.str;
        default = "A strfry Nostr relay";
        description = "Relay description (NIP-11).";
      };

      pubkey = mkOption {
        type = types.str;
        default = "";
        description = "Relay admin pubkey (NIP-11).";
      };

      contact = mkOption {
        type = types.str;
        default = "";
        description = "Relay admin contact (NIP-11).";
      };
    };

    events = {
      maxEventSize = mkOption {
        type = types.int;
        default = 65536;
        description = "Maximum event size in bytes.";
      };

      rejectEventsNewerThanSeconds = mkOption {
        type = types.int;
        default = 900;
        description = "Reject events created more than this many seconds in the future.";
      };

      rejectEventsOlderThanSeconds = mkOption {
        type = types.int;
        default = 94608000;  # 3 years
        description = "Reject events older than this many seconds.";
      };

      maxNumTags = mkOption {
        type = types.int;
        default = 2000;
        description = "Maximum number of tags per event.";
      };

      maxTagValSize = mkOption {
        type = types.int;
        default = 1024;
        description = "Maximum size of a tag value in bytes.";
      };
    };

    router = {
      enable = mkEnableOption "strfry router for syncing with remote relays";

      configFile = mkOption {
        type = types.nullOr types.path;
        default = null;
        description = "Path to router config file.";
      };

      config = mkOption {
        type = types.str;
        default = "";
        description = "Router configuration (used if configFile is null).";
      };
    };

    extraConfig = mkOption {
      type = types.lines;
      default = "";
      description = "Extra configuration to append to strfry.conf.";
    };
  };

  config = mkIf cfg.enable {
    users.users.${cfg.user} = {
      isSystemUser = true;
      group = cfg.group;
      home = cfg.dataDir;
      createHome = true;
      description = "strfry relay user";
    };

    users.groups.${cfg.group} = {};

    systemd.services.strfry = {
      description = "strfry Nostr relay";
      wantedBy = [ "multi-user.target" ];
      after = [ "network.target" ];

      serviceConfig = {
        Type = "simple";
        User = cfg.user;
        Group = cfg.group;
        ExecStart = "${cfg.package}/bin/strfry --config=${configFile} relay";
        Restart = "on-failure";
        RestartSec = "5s";

        # Hardening
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        ReadWritePaths = [ cfg.dataDir ];
        ProtectKernelTunables = true;
        ProtectControlGroups = true;
        RestrictRealtime = true;
        RestrictNamespaces = true;
        LockPersonality = true;
        MemoryDenyWriteExecute = true;
        RestrictAddressFamilies = [ "AF_INET" "AF_INET6" "AF_UNIX" ];
      };
    };

    systemd.services.strfry-router = mkIf cfg.router.enable {
      description = "strfry router for relay synchronization";
      wantedBy = [ "multi-user.target" ];
      after = [ "strfry.service" "network-online.target" ];
      requires = [ "strfry.service" ];
      wants = [ "network-online.target" ];

      serviceConfig = {
        Type = "simple";
        User = cfg.user;
        Group = cfg.group;
        ExecStart = "${cfg.package}/bin/strfry --config=${configFile} router ${routerConfigFile}";
        Restart = "on-failure";
        RestartSec = "5s";

        # Hardening (same as relay)
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        ReadWritePaths = [ cfg.dataDir ];
        ProtectKernelTunables = true;
        ProtectControlGroups = true;
        RestrictRealtime = true;
        RestrictNamespaces = true;
        LockPersonality = true;
        MemoryDenyWriteExecute = true;
        RestrictAddressFamilies = [ "AF_INET" "AF_INET6" "AF_UNIX" ];
      };
    };
  };
}
