# The house's Sonos speakers as sound outputs: "Living Room (Sonos)",
# "Bedroom (Sonos)" and "Every room (Sonos)", beside the desktop's own. Picked
# in the sound settings, the speakers play whatever the desktop does; picking
# anything else stops them.
#
# They're the first Play:5s, without AirPlay, so they're given what they
# can play: a radio station. Each output is a null sink whose sound is
# encoded to MP3 and served over HTTP (sonos-stream), and sonos-follow tells
# the speakers to tune in to it, every room grouped behind the first so they
# stay in time. Over TCP and with a radio's buffer, it doesn't drop out; it
# does run a couple of seconds behind (fine for music, not for video).
#
# The stream is all the desktop plays, so only the speakers may connect.
{ lib, ... }:
let
  speakers = import ../../ark/services/home/_speakers.nix;
  port = 8701;

  slug = room: lib.toLower (lib.replaceStrings [ " " ] [ "-" ] room);
  # Output name -> the rooms it plays in.
  outputs =
    lib.mapAttrs' (room: _: lib.nameValuePair "sonos-${slug room}" [ room ]) speakers
    // {
      sonos-every-room = lib.attrNames speakers;
    };
  describe =
    name: rooms: if name == "sonos-every-room" then "Every room (Sonos)" else "${lib.head rooms} (Sonos)";
in
{
  den.aspects.gui.nixos =
    { pkgs, config, ... }:
    let
      stream = pkgs.writeShellApplication {
        name = "sonos-stream";
        runtimeInputs = [
          pkgs.pulseaudio
          pkgs.lame
        ];
        text = ''
          # The request, read to its blank line; its path names the output.
          read -r -t 5 _ path _ || exit 0
          while IFS= read -r -t 2 header; do
            [ -z "''${header%$'\r'}" ] && break
          done || true
          sink=''${path#/}
          sink=''${sink%.mp3}
          case $sink in
            ${lib.concatStringsSep " | " (lib.attrNames outputs)}) ;;
            *)
              printf 'HTTP/1.0 404 Not Found\r\n\r\n'
              exit 0
              ;;
          esac
          printf 'HTTP/1.0 200 OK\r\nContent-Type: audio/mpeg\r\nicy-name: %s\r\n\r\n' "${config.networking.hostName}"
          # Silence while nothing plays, so the speaker keeps listening.
          parec --device="$sink.monitor" --raw --format=s16le --rate=44100 --channels=2 \
            | lame -r -s 44.1 --signed --little-endian --bitwidth 16 -b 320 --cbr --quiet - -
        '';
      };

      follow = pkgs.writeShellApplication {
        name = "sonos-follow";
        runtimeInputs = [
          pkgs.pulseaudio
          pkgs.curl
          pkgs.gnugrep
          pkgs.iproute2
        ];
        text = ''
          declare -A addr=(${lib.concatStrings (lib.mapAttrsToList (r: a: ''["${r}"]="${a}" '') speakers)})
          declare -A rooms=(${
            lib.concatStrings (lib.mapAttrsToList (n: rs: ''[${n}]="${lib.concatStringsSep ":" rs}" '') outputs)
          })

          soap() { # room service action arguments
            curl --silent --show-error --fail --max-time 5 \
              -H 'Content-Type: text/xml; charset="utf-8"' \
              -H "SOAPACTION: \"urn:schemas-upnp-org:service:$2:1#$3\"" \
              --data "<?xml version=\"1.0\"?><s:Envelope xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\" s:encodingStyle=\"http://schemas.xmlsoap.org/soap/encoding/\"><s:Body><u:$3 xmlns:u=\"urn:schemas-upnp-org:service:$2:1\"><InstanceID>0</InstanceID>$4</u:$3></s:Body></s:Envelope>" \
              "http://''${addr[$1]}:1400/MediaRenderer/$2/Control" >/dev/null
          }
          rincon() {
            curl --silent --fail --max-time 5 "http://''${addr[$1]}:1400/xml/device_description.xml" \
              | grep -om1 'RINCON_[0-9A-F]*'
          }

          start() { # output
            local first others room self
            IFS=: read -ra others <<<"''${rooms[$1]}"
            first=''${others[0]}
            others=("''${others[@]:1}")
            # This desktop's address as the speakers see it.
            self=$(ip -4 route get "''${addr[$first]}" | grep -oP 'src \K\S+') || return 0
            echo "Playing $1 in ''${rooms[$1]//:/, }"
            soap "$first" AVTransport SetAVTransportURI \
              "<CurrentURI>x-rincon-mp3radio://$self:${toString port}/$1.mp3</CurrentURI><CurrentURIMetaData></CurrentURIMetaData>" \
              || { echo "$first did not answer: not at home?"; return 0; }
            for room in "''${others[@]}"; do
              soap "$room" AVTransport SetAVTransportURI \
                "<CurrentURI>x-rincon:$(rincon "$first")</CurrentURI><CurrentURIMetaData></CurrentURIMetaData>" || true
            done
            soap "$first" AVTransport Play "<Speed>1</Speed>" || true
          }

          stop() { # output
            local room list
            IFS=: read -ra list <<<"''${rooms[$1]}"
            echo "Stopping $1"
            soap "''${list[0]}" AVTransport Stop "" || true
            # Each room back on its own.
            for room in "''${list[@]:1}"; do
              soap "$room" AVTransport BecomeCoordinatorOfStandaloneGroup "" || true
            done
          }

          current=""
          follow() {
            local new
            new=$(pactl get-default-sink) || return 0
            [ "$new" = "$current" ] && return 0
            [ -n "$current" ] && [ -n "''${rooms[$current]:-}" ] && stop "$current"
            [ -n "''${rooms[$new]:-}" ] && start "$new"
            current=$new
          }
          trap '[ -n "''${rooms[$current]:-}" ] && stop "$current"; exit 0' TERM INT

          # The default output now, and again each time it changes.
          while IFS= read -r event; do
            case $event in "" | *"on server"*) follow ;; esac
          done < <(echo; pactl subscribe)
        '';
      };
    in
    {
      services.pipewire.extraConfig.pipewire."60-sonos"."context.objects" = lib.mapAttrsToList (name: rooms: {
        factory = "adapter";
        args = {
          "factory.name" = "support.null-audio-sink";
          "node.name" = name;
          "node.description" = describe name rooms;
          "media.class" = "Audio/Sink";
          "audio.position" = "FL,FR";
          # Its volume is the stream's.
          "monitor.channel-volumes" = true;
        };
      }) outputs;

      systemd.user.sockets.sonos-stream = {
        description = "The sound for the Sonos speakers";
        wantedBy = [ "sockets.target" ];
        socketConfig = {
          ListenStream = port;
          Accept = true;
        };
      };
      systemd.user.services."sonos-stream@" = {
        description = "The sound for a Sonos speaker";
        serviceConfig = {
          ExecStart = lib.getExe stream;
          StandardInput = "socket";
          StandardOutput = "socket";
          StandardError = "journal";
        };
      };

      systemd.user.services.sonos-follow = {
        description = "Play on the Sonos speakers while one is the output";
        wantedBy = [ "default.target" ];
        after = [ "pipewire-pulse.socket" ];
        serviceConfig = {
          ExecStart = lib.getExe follow;
          # Also when PipeWire restarts, which ends `pactl subscribe`.
          Restart = "always";
          RestartSec = 5;
        };
      };

      networking.firewall.extraCommands = lib.concatMapStrings (a: ''
        iptables -A nixos-fw -p tcp -s ${a} --dport ${toString port} -j nixos-fw-accept
      '') (lib.attrValues speakers);
    };
}
