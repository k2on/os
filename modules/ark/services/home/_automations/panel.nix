# One panel's automations, all laid out alike (lib.nix `layout`): the toggle
# switches `toggle.target` (and `toggle.plugs` with it), brighter and dimmer
# step `brightness.lamps` (a double press goes to full or the lowest), and
# the spare button, when given, does `spare.actions`. Each automation keeps
# the id and alias it was made with in the UI.
{ l, lib }:
{
  remote,
  flipped ? false,
  toggle,
  brightness,
  spare ? null,
}:
let
  b = l.layout flipped;
  plugs = toggle.plugs or [ ];
  # The toggle's lights, in a template: an area's, or the entities named.
  lights =
    if toggle.target ? area_id then
      "area_entities('${toggle.target.area_id}') | select('match', 'light\\\\.')"
    else
      builtins.toJSON (lib.toList toggle.target.entity_id);
  switch = on: [
    {
      action = "light.turn_${on}";
      inherit (toggle) target;
    }
    {
      action = "switch.turn_${on}";
      target.entity_id = plugs;
    }
  ];
in
[
  {
    inherit (toggle) id alias;
    triggers = [ (l.press remote b.toggle) ];
    actions =
      if plugs == [ ] then
        [
          {
            action = "light.toggle";
            inherit (toggle) target;
          }
        ]
      else
        # Off if anything is on, else all on, so the lights and plugs stay
        # together (each toggled by itself, one left on would flip apart).
        [
          {
            choose = [
              {
                conditions = [
                  {
                    condition = "template";
                    value_template = "{{ (${lights} | list + ${builtins.toJSON plugs}) | select('is_state', 'on') | list | count > 0 }}";
                  }
                ];
                sequence = switch "off";
              }
            ];
            default = switch "on";
          }
        ];
    mode = "single";
  }
  {
    inherit (brightness) id alias;
    description = "Opposite the toggle: button ${toString b.up} brighter, button ${toString b.down} dimmer, a quarter of full brightness a press; a double press goes to full or the lowest";
    triggers = [
      (l.press remote b.up // { id = "up"; })
      (l.press remote b.down // { id = "down"; })
      (l.double remote b.up // { id = "max"; })
      (l.double remote b.down // { id = "min"; })
    ];
    actions = l.brightness { inherit (brightness) lamps adaptiveLighting; };
    mode = "queued";
  }
]
++ (
  if spare == null then
    [ ]
  else
    [
      {
        inherit (spare) id alias actions;
        triggers = [ (l.press remote b.spare) ];
        mode = "single";
      }
    ]
)
