# Cloth Lab (experimental)

Open **Garage > Rider > Cloth Lab: cut & sew (experimental)** (also on Design).
Your saved cut and PNG only show on the rider with **Settings > Visuals > Graphics >
More options > Cloth Lab shirts** on. It's off by default: solving the cloth takes 9-18 ms a frame on
a laptop.
It runs in an isolated 3D viewport with a copy of the rider and the actual
runtime sewing solver, not a separate mesh animation. No changes were made to
bike forces, mass, inertia, rider segments or collision bodies.

## Making a top
1. Select T-shirt, Long-sleeve jersey or Long tee.
2. Adjust bagginess/width, body length and sleeve length. Select a pattern piece
   on the cutting table or in the panel list and adjust its own cut width/height.
3. Choose a seam in the seam inspector. The two matching boundaries and their
   stitches are highlighted. Use Drape / assembly for the separated 3D pieces,
   and Unsew / Sew to inspect physical connections. Every seam must be sewn
   before wearing the garment. The templates have four pieces and ten
   corresponding, indexed connections. Neck, hem and cuffs are open.
4. Choose Relaxed, T-pose or the captured Garage riding pose; drag the 3D view
   to orbit, scroll to zoom, toggle anchors/mesh, and test airflow from 0–25 m/s
   with simulation running. Shoulder support, bending, damping and air response
   can be adjusted. Thickness (1–15 mm) adds clearance around the rider.
   Stretch (0–1) controls how readily the cloth extends under tension.
   Higher values allow more stretch. Reset cloth resets simulation without discarding the pattern.
5. Save & wear saves the cut for the selected top and returns to the Garage.

## Custom skins / modding
- Export pattern writes a versioned JSON containing the parametric settings,
  original metre-space outlines, and edge/seam metadata.
- For artwork alone, select the top and use **PNG template**. No JSON is
  needed. The [ready-made templates](cloth-templates/) match the default cuts.
  Export a fresh template for a different fit or custom cut.
- Keep the 2048 × 2048 canvas. Put graphics on a new layer inside the labelled
  outlines. All panels face upright. Extend full-panel colours to the outlines
  for bleed. Hide the guide layer and export a transparent PNG. Clear areas
  retain Garage colours and graphics.
- Choose **Import PNG**, check the preview and click **Save & wear**. The
  importer accepts square PNGs up to 4096 px and 32 MiB. Previously saved
  skins still load. To reuse an old raw UV image in this importer, mirror
  the front horizontally, flip the left sleeve vertically and rotate the
  right sleeve 180 degrees.
- Import pattern validates the version, garment type and supported numeric
  properties. Select the corresponding garment type before importing. Import
  JSON, then import the PNG designed for that same cut.
- Exported geometric outlines and edge connectivity are reference metadata in
  v1; the importer regenerates the canonical four-panel topology from the
  supported settings rather than trusting arbitrary indices. Creating new
  polygons, holes, arbitrary seam graphs and custom body anchors is not yet
  implemented. An open seam is preview-only.
- user://sewn_tops.json holds local custom cuts. The optional
  user://sewn_skin_<style>.png holds local custom artwork for that style.
  Save & wear persists edits. Discard / back leaves saved settings alone.
  Existing Garage artwork and colour controls remain available without a custom skin.

## Technical design and current limitations
- sewn_pattern.gd: parametric front/back and sleeve panels, metre-space
  developed pattern coordinates, triangulation, named edges, seam pairs,
  bounded v1 settings and atlas layout.
- sewn_cloth.gd: position-based fabric, stretch/shear/flex constraints,
  hard coincident stitches with shared particle degrees of freedom but separate
  render UV islands. Only the collar/shoulder strip has positional body
  support; loose cuff angle/slide guides prevent the openings leaving the arms.
  Animated elliptical torso and capsule limb contacts are visual-only.
  Gravity, relative airflow and smoothed acceleration drive free particles.
  Normals are regenerated on the displaced mesh. A 60Hz fixed step with a
  capped catch-up budget avoids unbounded work.
- sewn_studio.gd and sewn_pattern_view.gd: editor, isolated preview and
  settings/texture import/export.
- rider_skin.gd: nearby local rider replaces only its legacy shirt surface.
  The skin underneath remains in the original mesh. The original shirt is
  restored on fallback, outfit change, dummy/bunny or POV mesh replacement.
  Chest armour, hoodie, trousers, remote riders and distant riders keep the
  legacy clothing path. Custom PNG skins and cuts are local, not networked.
- The pattern metrics are bounded near the pre-shaped cap/neck layout to avoid
  implausibly short edges at curved regions. This is a parametric pattern
  approximation rather than a full CAD sewing-pattern solver.
- Approximate body contacts and cuff guides can still clip during extreme
  poses; there is no fabric self-collision, multilayer cloth, full arbitrary
  pattern editing, hoodie hood, pants/boot tuck solver, or mod.io integration
  in this pass. Benchmark on the actual target GPU/CPU before enabling at
  higher mesh density; the current simulation is on the CPU.

## Checks
Use Godot 4.7.2, muted, with a scratch user data directory so the test cannot
overwrite your actual look. For example on Linux, from the project root:

    d=$(mktemp -d)
    XDG_DATA_HOME="$d" godot --headless --audio-driver Dummy --path . -s tools/sewn_cloth_check.gd
    rm -rf "$d"
    d=$(mktemp -d)
    XDG_DATA_HOME="$d" godot --headless --audio-driver Dummy --path . -s tools/sewn_studio_check.gd
    rm -rf "$d"

The solver check exercises seams, cloth movement, hard anchors, opening seams,
and moving shoulders. The studio check saves and reloads a pattern and PNG,
and verifies the live rider replaces and restores the correct shirt surface.
