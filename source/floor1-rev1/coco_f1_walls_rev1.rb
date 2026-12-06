# encoding: UTF-8
#
# COCO OFFICE - Floor 1 meeting rooms, wall change rev.1 (06 DEC 2026)
# ---------------------------------------------------------------------------
# What it does (matches CAD "COCO OFFICE plan 06-12-26 rev1.dxf", sheet ID-101):
#   Exterior wall on grid D, rooms between grid 3-4 and 4-5:
#     - the glass-block wall there is moved to a hidden tag (not deleted)
#     - W1 brick wall 100 mm, 2.0 m each side of grid 4
#     - W2 terracotta breeze-block wall (modern pattern) on the outer 1.9 m
#       of each room, with fixed glass + aluminium frame on the inside
#   Interior wall on grid C (same two rooms):
#     - W1 brick replaces the glass panels at the grid 3 end (room 3-4)
#       and at the grid 5 end (room 4-5); the glass next to the doors stays
#   Room 5-6: its glass-block wall also becomes W2 breeze block + glass.
#
# How to run (SketchUp 2023):
#   1. Open the original model (COCO OFFICE-06-11-29.skp).
#   2. Window > Ruby Console, then type:
#        load 'C:/path/to/coco_f1_walls_rev1.rb'
#   3. Check the summary dialog and press Yes.
#   The script saves the result as a NEW file next to the original:
#   "<original name> rev1 06-12-26.skp". The original file is not changed.
#
# Editing later:
#   - New walls are groups inside "COCO F1 rev1 - meeting room walls".
#   - Tags: "F1 W1 ผนังก่ออิฐ", "F1 W2 ช่องลมดินเผา", "F1 กระจก fixed".
#   - Breeze-block module is the component "W2 ช่องลมดินเผา 200x200":
#     edit one block and every block updates.
#   - Old glass-block / glass panels are on the hidden tag
#     "F1 ของเดิม rev0 (ซ่อน)". Turn the tag on to see them again.
# ---------------------------------------------------------------------------

module CocoF1WallsRev1
  extend self

  TAG_BRICK  = 'F1 W1 ผนังก่ออิฐ'.freeze
  TAG_BREEZE = 'F1 W2 ช่องลมดินเผา'.freeze
  TAG_GLASS  = 'F1 กระจก fixed'.freeze
  TAG_OLD    = 'F1 ของเดิม rev0 (ซ่อน)'.freeze
  ROOT_NAME  = 'COCO F1 rev1 - meeting room walls'.freeze

  # design values in metres (same as the CAD)
  COL_HALF     = 0.10  # half column width
  SPLIT        = 2.00  # brick/breeze split measured from grid 3 and from grid 4
  BRICK_T      = 0.10  # W1 thickness
  BREEZE_T     = 0.10  # W2 thickness
  BREEZE_PITCH = 0.20  # target module incl. 10 mm joint
  GLASS_W0     = 0.13  # fixed glass frame from exterior face (inside)
  GLASS_W1     = 0.18
  FRAME        = 0.05  # aluminium frame width

  def m(v); v.to_f.m; end
  def to_m(len); len.to_f.to_m; end

  # ------------------------------------------------------------ geometry utils
  def world_bbox(ent, tr)
    bb = ent.respond_to?(:definition) ? ent.definition.bounds : ent.bounds
    out = Geom::BoundingBox.new
    return out if bb.empty?
    t = ent.respond_to?(:definition) ? tr * ent.transformation : tr
    (0..7).each { |i| out.add(bb.corner(i).transform(t)) }
    out
  end

  def defn_of(inst)
    inst.respond_to?(:definition) ? inst.definition : nil
  end

  def instance?(e)
    e.is_a?(Sketchup::Group) || e.is_a?(Sketchup::ComponentInstance)
  end

  # --------------------------------------------------------- material search
  def glass_block_material(model)
    model.materials.find do |mat|
      tex = mat.texture
      tex && tex.filename.to_s =~ /brique|glass.?block|verre/i
    end || model.materials.find { |mat| mat.name =~ /\A\[?\*?8\]?\z/ }
  end

  def glass_material?(mat)
    !mat.nil? && mat.name.to_s =~ /glass|translucent|กระจก/i
  end

  # memo: does a definition (recursively) use a material that passes the test?
  def def_uses?(defn, key, memo, &test)
    k = [defn.object_id, key]
    return memo[k] if memo.key?(k)
    memo[k] = false
    res = defn.entities.any? do |e|
      if e.is_a?(Sketchup::Face)
        test.call(e.material) || test.call(e.back_material)
      elsif instance?(e)
        test.call(e.material) || def_uses?(e.definition, key, memo, &test)
      else
        false
      end
    end
    memo[k] = res
  end

  def def_direct?(defn, &test)
    defn.entities.any? do |e|
      e.is_a?(Sketchup::Face) && (test.call(e.material) || test.call(e.back_material))
    end
  end

  # collect world bboxes of "carriers": instances whose faces end up showing the
  # material (painted directly, or inherited from a painted parent instance)
  def carriers(ents, tr, key, memo, out, paint = nil, &test)
    ents.each do |e|
      next unless instance?(e)
      next unless e.visible? && e.layer.visible?
      eff = e.material || paint
      painted = test.call(eff)
      deep = def_uses?(e.definition, key, memo, &test)
      next unless painted || deep
      direct = e.definition.entities.any? do |f|
        f.is_a?(Sketchup::Face) && (test.call(f.material || eff) || test.call(f.back_material))
      end
      out << world_bbox(e, tr) if direct
      carriers(e.definition.entities, tr * e.transformation, key, memo, out, eff, &test)
    end
    out
  end

  # ------------------------------------------------------- hide helpers
  # Frame: origin O (grid 3 on exterior face, floor level), ux along wall
  # (grid 3 -> grid 6), wx inward, z up. Region = [u0,u1] x [w0,w1] x [z0,z1].
  def local(pt)
    v = pt - @o
    [to_m(v % @ux), to_m(v % @wx), to_m(v.z)]
  end

  def bbox_local(bb)
    return nil if bb.empty?
    us = []; ws = []; zs = []
    (0..7).each do |i|
      u, w, z = local(bb.corner(i))
      us << u; ws << w; zs << z
    end
    [us.min, us.max, ws.min, ws.max, zs.min, zs.max]
  end

  # rule: hide when fully inside the region, or (when allow_partial) when it sits
  # inside the w/z band, is short (< 1.2 m along the wall) and overlaps > 5 cm
  def classify(lb, reg, allow_partial)
    return :out if lb.nil?
    u0, u1, w0, w1, z0, z1 = lb
    tol = 0.02
    return :out if u1 < reg[:u0] - tol || u0 > reg[:u1] + tol ||
                   w1 < reg[:w0] - tol || w0 > reg[:w1] + tol ||
                   z1 < reg[:z0] - tol || z0 > reg[:z1] + tol
    inside_band = w0 >= reg[:w0] - tol && w1 <= reg[:w1] + tol &&
                  z0 >= reg[:z0] - tol && z1 <= reg[:z1] + tol
    return :hide if inside_band && u0 >= reg[:u0] - tol && u1 <= reg[:u1] + tol
    if allow_partial && inside_band && (u1 - u0) < 1.2
      ov = [u1, reg[:u1]].min - [u0, reg[:u0]].max
      return :hide if ov > 0.05
    end
    :partial
  end

  def hide_in(ents, tr, reg, allow_partial, stats)
    ents.to_a.each do |e|
      next if e.deleted?
      next unless e.visible?
      next if e.layer == @tag_old
      next unless e.layer.visible?
      if instance?(e)
        next if e.name == ROOT_NAME
        lb = bbox_local(world_bbox(e, tr))
        case classify(lb, reg, allow_partial)
        when :hide
          e.layer = @tag_old
          stats[:hidden] << lb
        when :partial
          e.make_unique if e.is_a?(Sketchup::ComponentInstance) && e.definition.count_instances > 1
          e.make_unique if e.is_a?(Sketchup::Group) && e.definition.count_instances > 1
          hide_in(e.definition.entities, tr * e.transformation, reg, allow_partial, stats)
        end
      elsif e.is_a?(Sketchup::Face)
        lb = bbox_local(world_bbox(e, tr))
        if classify(lb, reg, allow_partial) == :hide
          e.layer = @tag_old
          e.edges.each { |ed| ed.layer = @tag_old if ed.faces.all? { |f| f.layer == @tag_old } }
          stats[:faces] += 1
          stats[:hidden] << lb
        end
      end
    end
  end

  # leaf items (instances with faces / faces) intersecting a region, for gap checks
  def leaves_in(ents, tr, reg, out, long_ok = false)
    ents.each do |e|
      next unless e.visible? && e.layer.visible?
      if instance?(e)
        next if e.name == ROOT_NAME
        lb = bbox_local(world_bbox(e, tr))
        next if classify(lb, reg, false) == :out
        if e.definition.entities.any? { |x| x.is_a?(Sketchup::Face) } && ((lb[1] - lb[0]) < (long_ok ? 5.0 : 1.5))
          out << lb
        else
          leaves_in(e.definition.entities, tr * e.transformation, reg, out, long_ok)
        end
      elsif e.is_a?(Sketchup::Face)
        lb = bbox_local(world_bbox(e, tr))
        out << lb if classify(lb, reg, false) != :out && ((lb[1] - lb[0]) < (long_ok ? 5.0 : 1.5))
      end
    end
    out
  end

  # ------------------------------------------------------- builders
  def vec(u, w, z)
    Geom::Vector3d.new(@ux_n.x * m(u) + @wx_n.x * m(w), @ux_n.y * m(u) + @wx_n.y * m(w), m(z))
  end

  def pt(u, w, z)
    @o.offset(vec(u, w, z))
  end

  def box(ents, u0, u1, w0, w1, z0, z1, mat)
    f = ents.add_face(pt(u0, w0, z0), pt(u1, w0, z0), pt(u1, w1, z0), pt(u0, w1, z0))
    f.reverse! if f.normal.z < 0   # normal up, then extrude up
    f.pushpull(m(z1 - z0))
    ents.grep(Sketchup::Face).each { |x| x.material = mat; x.back_material = mat }
  end

  def new_group(parent, name, tag)
    g = parent.add_group
    g.name = name
    g.layer = tag
    g
  end

  def brick_wall(parent, name, u0, u1, w0, w1, z0, z1)
    g = new_group(parent, name, @tag_brick)
    box(g.entities, u0, u1, w0, w1, z0, z1, @mat_brick)
    g
  end

  def glass_panel(parent, name, u0, u1, w0, w1, z0, z1, mullions = [])
    g = new_group(parent, name, @tag_glass)
    e = g.entities
    fr = FRAME
    box(e.add_group.entities, u0, u1, w0, w1, z0, z0 + fr, @mat_alu)
    box(e.add_group.entities, u0, u1, w0, w1, z1 - fr, z1, @mat_alu)
    ([u0, u1 - fr] + mullions.map { |mu| mu - fr / 2 }).each do |a|
      box(e.add_group.entities, a, a + fr, w0, w1, z0 + fr, z1 - fr, @mat_alu)
    end
    gm = (w0 + w1) / 2.0
    box(e.add_group.entities, u0 + fr, u1 - fr, gm - 0.003, gm + 0.003, z0 + fr, z1 - fr, @mat_glass)
    g
  end

  # local: x along wall (0..bw), y thickness (0..t, inward), z up (0..bh).
  # Modern "angled side" pattern: top/bottom slab + two fins whose sides are
  # slanted through the thickness, so the opening runs diagonally.
  def breeze_shape(bw, bh, t)
    s  = [bh * 0.15, 0.03].min                 # slab thickness
    w  = bw * 0.50                             # clear opening at the face
    sh = bw * 0.25                             # sideways shift through the wall
    a  = (bw - w - sh) / 2.0
    fins = [
      [[0, 0], [a, 0], [a + sh, t], [0, t]],
      [[a + w, 0], [bw, 0], [bw, t], [a + w + sh, t]]
    ]
    { slab: s, fins: fins }
  end

  def prism(ents, poly, z0, z1, mat)
    g = ents.add_group
    f = g.entities.add_face(poly.map { |x, y| Geom::Point3d.new(m(x), m(y), m(z0)) })
    f.reverse! if f.normal.z < 0
    f.pushpull(m(z1 - z0))
    g.entities.grep(Sketchup::Face).each { |x| x.material = mat; x.back_material = mat }
    g
  end

  def breeze_def(model, bw, bh, t)
    name = format('W2 ช่องลมดินเผา ลายเฉียง (%.0fx%.0f)', bw * 1000, bh * 1000)
    d = model.definitions[name]
    return d if d
    d = model.definitions.add(name)
    d.description = 'Terracotta breeze block, modern angled-side pattern. Edit this to change every block.'
    sp = breeze_shape(bw, bh, t)
    sl = sp[:slab]
    box_pts = [[0, 0], [bw, 0], [bw, t], [0, t]]
    prism(d.entities, box_pts, 0, sl, @mat_terra)
    prism(d.entities, box_pts, bh - sl, bh, @mat_terra)
    sp[:fins].each { |poly| prism(d.entities, poly, sl, bh - sl, @mat_terra) }
    d
  end

  def breeze_wall(parent, model, name, u0, u1, w0, w1, z0, z1)
    g = new_group(parent, name, @tag_breeze)
    width = u1 - u0
    height = z1 - z0
    nu = [(width / BREEZE_PITCH).round, 1].max
    nz = [(height / BREEZE_PITCH).round, 1].max
    pu = width / nu
    pz = height / nz
    joint = 0.01
    d = breeze_def(model, pu - joint, pz - joint, w1 - w0)
    # mortar backing frame (thin) so joints read as mortar
    nu.times do |i|
      nz.times do |k|
        u = u0 + i * pu + joint / 2
        z = z0 + k * pz + joint / 2
        # local y must point inward (wx). If ux x wx is not +Z, flip.
        if @right_handed
          t = Geom::Transformation.axes(pt(u, w0, z), @ux_n, @wx_n, Z_AXIS)
        else
          t = Geom::Transformation.axes(pt(u, w1, z), @ux_n, @wx_n.reverse, Z_AXIS)
        end
        g.entities.add_instance(d, t)
      end
    end
    g
  end

  # ------------------------------------------------------- main
  def run
    model = Sketchup.active_model
    if model.entities.any? { |x| instance?(x) && x.name == ROOT_NAME }
      UI.messagebox("ไฟล์นี้ถูกแก้ด้วยสคริปต์ไปแล้ว\nกรุณาเปิดไฟล์ต้นฉบับ (COCO OFFICE-06-11-29.skp) แล้วรันใหม่")
      return
    end
    mat = glass_block_material(model)
    unless mat
      UI.messagebox('ไม่พบวัสดุบล็อกแก้ว (brique-de-verre) ในโมเดล สคริปต์หยุดโดยไม่แก้ไขอะไร')
      return
    end
    memo = {}
    boxes = carriers(model.entities, IDENTITY, :gb, memo, []) { |mm| mm == mat }
    return UI.messagebox('ไม่พบผนังบล็อกแก้วในโมเดล') if boxes.empty?

    zmin_all = boxes.map { |b| b.min.z }.min
    f1 = boxes.select { |b| b.min.z < zmin_all + 3.05.m }

    # cluster by orientation/plane
    clusters = Hash.new { |h, k| h[k] = [] }
    f1.each do |b|
      dx = b.width; dy = b.height
      axis = dx >= dy ? :x : :y
      c = axis == :x ? (b.min.y + b.max.y) / 2 : (b.min.x + b.max.x) / 2
      clusters[[axis, (to_m(c) / 0.3).round]] << b
    end
    span = lambda do |(axis, _), bs|
      lo = bs.map { |b| axis == :x ? b.min.x : b.min.y }.min
      hi = bs.map { |b| axis == :x ? b.max.x : b.max.y }.max
      to_m(hi - lo)
    end
    key, fac = clusters.max_by { |k, bs| span.call(k, bs) }
    axis = key[0]
    len = span.call(key, fac)
    unless len.between?(10.0, 13.5)
      UI.messagebox(format('ผนังบล็อกแก้วชั้น 1 ที่พบยาว %.2f ม. (คาดไว้ประมาณ 11.8 ม.) สคริปต์หยุดโดยไม่แก้ไขอะไร', len))
      return
    end

    a_of = ->(b) { to_m(axis == :x ? b.min.x : b.min.y) }
    b_of = ->(b) { to_m(axis == :x ? b.max.x : b.max.y) }
    ivs = fac.map { |b| [a_of.call(b), b_of.call(b)] }.sort
    segs = []
    ivs.each do |a, b|
      if segs.empty? || a > segs[-1][1] + 0.06
        segs << [a, b]
      else
        segs[-1][1] = [segs[-1][1], b].max
      end
    end
    lo = segs.first[0]; hi = segs.last[1]
    if segs.size == 3
      ga = (segs[0][1] + segs[1][0]) / 2.0
      gb = (segs[1][1] + segs[2][0]) / 2.0
      wroom = gb - ga
      grids = [ga - wroom, ga, gb, gb + wroom]
    else
      wroom = (hi - lo + 2 * COL_HALF) / 3.0
      g0 = lo - COL_HALF
      grids = [g0, g0 + wroom, g0 + 2 * wroom, g0 + 3 * wroom]
    end

    # which end is grid 3? -> the end closer to the other floor-1 glass blocks
    mid_al = (lo + hi) / 2.0
    pc0 = fac.map { |b| to_m(axis == :x ? b.center.y : b.center.x) }.sum / fac.size
    others = (f1 - fac).select do |b|
      al = to_m(axis == :x ? b.center.x : b.center.y)
      pe = to_m(axis == :x ? b.center.y : b.center.x)
      (al - mid_al).abs < 14.0 && (pe - pc0).abs < 15.0
    end
    grid3_low = nil
    unless others.empty?
      cs = others.map { |b| to_m(axis == :x ? b.center.x : b.center.y) }
      cavg = cs.sum / cs.size
      grid3_low = (cavg - lo).abs < (cavg - hi).abs
    end
    plane_c = fac.map { |b| to_m(axis == :x ? b.center.y : b.center.x) }.sum / fac.size

    # exterior vs interior: look for glass panels about 4 m on either side
    gmemo = {}
    gl = carriers(model.entities, IDENTITY, :gl, gmemo, []) { |mm| glass_material?(mm) && mm != mat }
    side_hits = { 1 => [], -1 => [] }
    gl.each do |b|
      next unless b.min.z < zmin_all + 1.0.m && b.max.z > zmin_all + 1.0.m
      along = to_m(axis == :x ? b.center.x : b.center.y)
      next unless along.between?(grids[0], grids[3])
      th = axis == :x ? b.height : b.width
      next if to_m(th) > 0.15
      n = to_m(axis == :x ? b.center.y : b.center.x) - plane_c
      side_hits[n > 0 ? 1 : -1] << n if n.abs.between?(3.0, 5.0)
    end
    inward = side_hits[1].size >= side_hits[-1].size ? 1 : -1
    if side_hits[1].empty? && side_hits[-1].empty?
      UI.messagebox('หาแนวผนังกระจกด้านใน (แกน C) ไม่พบ สคริปต์หยุดโดยไม่แก้ไขอะไร')
      return
    end
    c_dist = side_hits[inward].sort[side_hits[inward].size / 2].abs

    if grid3_low.nil?
      res = UI.messagebox("หาไม่ได้ว่าด้านไหนเป็นแกน 3\nกด Yes ถ้าแกน 3 อยู่ด้านค่า #{axis.to_s.upcase} น้อย (No = ด้านค่ามาก)", MB_YESNOCANCEL)
      return if res == IDCANCEL
      grid3_low = (res == IDYES)
    end

    # frame
    ext_face = if inward > 0
                 fac.map { |b| to_m(axis == :x ? b.min.y : b.min.x) }.min
               else
                 fac.map { |b| to_m(axis == :x ? b.max.y : b.max.x) }.max
               end
    zf0 = to_m(f1.select { |b| fac.include?(b) }.map { |b| b.min.z }.min)
    zf1 = to_m(fac.map { |b| b.max.z }.max)
    g3 = grid3_low ? grids[0] : grids[3]
    @ux_n = axis == :x ? Geom::Vector3d.new(grid3_low ? 1 : -1, 0, 0) : Geom::Vector3d.new(0, grid3_low ? 1 : -1, 0)
    @wx_n = axis == :x ? Geom::Vector3d.new(0, inward, 0) : Geom::Vector3d.new(inward, 0, 0)
    @ux = @ux_n; @wx = @wx_n
    @right_handed = (@ux_n * @wx_n).z > 0
    @o = axis == :x ? Geom::Point3d.new(m(g3), m(ext_face), m(zf0)) : Geom::Point3d.new(m(ext_face), m(g3), m(zf0))
    wr = wroom
    g4 = wr; g5 = 2 * wr
    h = zf1 - zf0

    # show where grid 3 / grid 6 were detected and let the user confirm
    l3 = model.entities.add_text('แกน 3 ?', pt(0, -1.0, 1.5))
    l6 = model.entities.add_text('แกน 6 ?', pt(3 * wroom, -1.0, 1.5))
    model.active_view.zoom([l3, l6]) rescue nil
    model.active_view.refresh rescue nil
    ans = UI.messagebox("ดูป้าย \"แกน 3 ?\" และ \"แกน 6 ?\" ในโมเดล\nป้าย แกน 3 อยู่ฝั่งห้องประชุมที่ติดแกน 3 (ฝั่งโต๊ะพูล/ห้องน้ำ) ถูกต้องไหม?\nYes = ถูก, No = สลับฝั่ง, Cancel = หยุด", MB_YESNOCANCEL)
    l3.erase! if l3.valid?
    l6.erase! if l6.valid?
    return if ans == IDCANCEL
    if ans == IDNO
      grid3_low = !grid3_low
      g3 = grid3_low ? grids[0] : grids[3]
      @ux_n = @ux_n.reverse
      @ux = @ux_n
      @right_handed = (@ux_n * @wx_n).z > 0
      @o = axis == :x ? Geom::Point3d.new(m(g3), m(ext_face), m(zf0)) : Geom::Point3d.new(m(ext_face), m(g3), m(zf0))
    end

    msg = format("พบผนังบล็อกแก้วชั้น 1 ยาว %.2f ม. แบ่ง %d ช่วง\nระยะแกน %.2f ม. ผนังกระจกแกน C อยู่ห่างเข้าไป %.2f ม.\nความสูงผนัง %.2f ม.\n\nจะเปลี่ยนผนังห้องประชุมแกน 3-6 ตามแบบ rev1\nกด Yes เพื่อดำเนินการ (Undo ได้ในขั้นเดียว)",
                 len, segs.size, wr, c_dist, h)
    return unless UI.messagebox(msg, MB_YESNO) == IDYES

    model.start_operation('COCO F1 rev1 walls', true)
    begin
      layers = model.layers
      @tag_brick  = layers[TAG_BRICK]  || layers.add(TAG_BRICK)
      @tag_breeze = layers[TAG_BREEZE] || layers.add(TAG_BREEZE)
      @tag_glass  = layers[TAG_GLASS]  || layers.add(TAG_GLASS)
      @tag_old    = layers[TAG_OLD]    || layers.add(TAG_OLD)
      @tag_old.visible = false
      mats = model.materials
      @mat_brick = mats['W1 ผนังก่ออิฐฉาบทาสี'] || mats.add('W1 ผนังก่ออิฐฉาบทาสี').tap { |x| x.color = Sketchup::Color.new(236, 232, 222) }
      @mat_terra = mats['W2 ดินเผา terracotta'] || mats.add('W2 ดินเผา terracotta').tap { |x| x.color = Sketchup::Color.new(184, 98, 58) }
      @mat_alu   = mats['กรอบอลูมิเนียม'] || mats.add('กรอบอลูมิเนียม').tap { |x| x.color = Sketchup::Color.new(150, 152, 155) }
      @mat_glass = mats['กระจกใส fixed'] || mats.add('กระจกใส fixed').tap { |x| x.color = Sketchup::Color.new(200, 225, 235); x.alpha = 0.3 }

      # 1) hide old: exterior (grid D) glass-block wall in rooms 3-4 and 4-5
      stats_d = { hidden: [], faces: 0 }
      reg_d = { u0: COL_HALF, u1: 3 * wr - COL_HALF, w0: -0.08, w1: 0.12, z0: -0.02, z1: h }
      hide_in(model.entities, IDENTITY, reg_d, false, stats_d)

      # 2) hide old glass panels on grid C where brick goes
      c0 = c_dist - 0.07; c1 = c_dist + 0.07
      reg_c1 = { u0: COL_HALF, u1: SPLIT, w0: c0, w1: c1, z0: -0.02, z1: h - 0.3 }
      reg_c2 = { u0: g4 + SPLIT, u1: g5 - COL_HALF, w0: c0, w1: c1, z0: -0.02, z1: h - 0.3 }
      st_c1 = { hidden: [], faces: 0 }; st_c2 = { hidden: [], faces: 0 }
      hide_in(model.entities, IDENTITY, reg_c1, true, st_c1)
      hide_in(model.entities, IDENTITY, reg_c2, true, st_c2)

      root = model.entities.add_group
      root.name = ROOT_NAME
      e = root.entities

      # 3) exterior W1 / W2 + fixed glass
      brick_wall(e, 'W1 อิฐ แกน D ห้อง 3-4', SPLIT, g4 - COL_HALF, 0, BRICK_T, 0, h)
      brick_wall(e, 'W1 อิฐ แกน D ห้อง 4-5', g4 + COL_HALF, g4 + SPLIT, 0, BRICK_T, 0, h)
      breeze_wall(e, model, 'W2 ช่องลม แกน D ห้อง 3-4', COL_HALF, SPLIT, 0, BREEZE_T, 0, h)
      breeze_wall(e, model, 'W2 ช่องลม แกน D ห้อง 4-5', g4 + SPLIT, g5 - COL_HALF, 0, BREEZE_T, 0, h)
      g6 = 3 * wr
      breeze_wall(e, model, 'W2 ช่องลม แกน D ห้อง 5-6', g5 + COL_HALF, g6 - COL_HALF, 0, BREEZE_T, 0, h)
      glass_panel(e, 'กระจก fixed หลังช่องลม ห้อง 5-6', g5 + COL_HALF, g6 - COL_HALF, GLASS_W0, GLASS_W1, 0, h, [g5 + wr / 3.0, g5 + 2 * wr / 3.0])
      glass_panel(e, 'กระจก fixed หลังช่องลม ห้อง 3-4', COL_HALF, SPLIT, GLASS_W0, GLASS_W1, 0, h, [(COL_HALF + SPLIT) / 2.0])
      glass_panel(e, 'กระจก fixed หลังช่องลม ห้อง 4-5', g4 + SPLIT, g5 - COL_HALF, GLASS_W0, GLASS_W1, 0, h, [(g4 + SPLIT + g5 - COL_HALF) / 2.0])

      # 4) grid C bricks, height = top of the hidden glazing (fallback 2.55 m)
      top1 = st_c1[:hidden].map { |x| x[5] }.max || 2.55
      top2 = st_c2[:hidden].map { |x| x[5] }.max || 2.55
      cb0 = c_dist - 0.06; cb1 = c_dist + 0.06
      # bury the head rail that runs over the hidden panels
      [[:top1, COL_HALF, SPLIT], [:top2, g4 + SPLIT, g5 - COL_HALF]].each do |var, ua, ub|
        t0 = var == :top1 ? top1 : top2
        rails = leaves_in(model.entities, IDENTITY, { u0: ua, u1: ub, w0: c0, w1: c1, z0: t0 - 0.01, z1: t0 + 0.12 }, [], true)
        t1 = rails.select { |x| x[4] >= t0 - 0.02 && x[5] <= t0 + 0.12 }.map { |x| x[5] }.max
        if t1
          var == :top1 ? (top1 = t1) : (top2 = t1)
        end
      end

      # room 3-4: brick from column to SPLIT; close small gaps to the kept glass
      kept1 = leaves_in(model.entities, IDENTITY, { u0: SPLIT - 0.02, u1: SPLIT + 0.6, w0: c0, w1: c1, z0: 0.3, z1: 2.0 }, [])
      s1 = kept1.map { |x| x[0] }.select { |u| u >= SPLIT - 0.03 }.min
      end1 = SPLIT
      end1 = s1 if s1 && s1 - SPLIT < 0.08
      brick_wall(e, 'W1 อิฐ แกน C ห้อง 3-4', COL_HALF, end1, cb0, cb1, 0, top1)
      if s1 && s1 - SPLIT >= 0.08
        glass_panel(e, 'กระจก fixed แกน C ห้อง 3-4', SPLIT, s1, cb0 + 0.01, cb1 - 0.01, 0, top1)
      end

      # room 4-5: brick from g4+SPLIT to column; fill gap to the door frame with glass
      kept2 = leaves_in(model.entities, IDENTITY, { u0: g4 + SPLIT - 0.6, u1: g4 + SPLIT + 0.02, w0: c0, w1: c1, z0: 0.3, z1: 2.0 }, [])
      e2 = kept2.map { |x| x[1] }.select { |u| u <= g4 + SPLIT + 0.03 }.max
      st2 = g4 + SPLIT
      st2 = e2 if e2 && st2 - e2 < 0.08
      brick_wall(e, 'W1 อิฐ แกน C ห้อง 4-5', st2, g5 - COL_HALF, cb0, cb1, 0, top2)
      if e2 && st2 - e2 >= 0.08
        glass_panel(e, 'กระจก fixed แกน C ห้อง 4-5', e2, st2, cb0 + 0.01, cb1 - 0.01, 0, top2)
      end

      model.commit_operation
      # save as a NEW version next to the original; the original file stays untouched
      saved = nil
      if model.path && !model.path.empty?
        dir = File.dirname(model.path)
        base = File.basename(model.path, '.skp').sub(/[-_ ]?rev\d+.*\z/i, '')
        saved = File.join(dir, "#{base} rev1 06-12-26.skp")
        model.save(saved)
      end
      UI.messagebox("บันทึกเป็นไฟล์ใหม่แล้ว:\n#{saved}\n(ไฟล์เดิมไม่ถูกแก้ไข)") if saved
      UI.messagebox(format("เสร็จแล้ว\nซ่อนของเดิม: แกน D %d ชิ้น, แกน C %d + %d ชิ้น\nของใหม่อยู่ในกลุ่ม \"%s\"\nของเดิมอยู่ใน tag \"%s\" (ซ่อนไว้)\nถ้าไม่ถูกต้อง กด Edit > Undo ครั้งเดียว",
                           stats_d[:hidden].size, st_c1[:hidden].size, st_c2[:hidden].size, ROOT_NAME, TAG_OLD))
    rescue StandardError => ex
      model.abort_operation
      UI.messagebox("เกิดข้อผิดพลาด ยกเลิกการแก้ไขทั้งหมดแล้ว:\n#{ex.class}: #{ex.message}\n#{ex.backtrace.first(3).join("\n")}")
    end
  end
end

CocoF1WallsRev1.run
