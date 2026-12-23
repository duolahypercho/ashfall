// wgslc <in.wgsl> <out prefix> [NAME=value ...]
//
// Compiles one self-contained WGSL file (includes already expanded by core/gpu.gd) and writes, for every entry point,
// <out prefix>.<entry>.spv (its entry point is renamed to "main", which Godot expects) plus one <out prefix>.json that lists
// the entry points with their bindings, so the engine can build uniform sets without a second description of the layout.
// NAME=value sets a WGSL `override`. Errors go to stderr with source context, exit code 1.
use naga::back::spv;
use naga::proc::{BoundsCheckPolicies, BoundsCheckPolicy};
use naga::{AddressSpace, ImageClass, ShaderStage, StorageAccess, TypeInner};
use std::{env, fs, process::exit};

fn fail(msg: String) -> ! {
    eprintln!("{msg}");
    exit(1)
}

fn main() {
    let args: Vec<String> = env::args().skip(1).collect();
    if args.len() < 2 {
        fail("usage: wgslc <in.wgsl> <out prefix> [NAME=value ...]".into());
    }
    let (input, out) = (&args[0], &args[1]);
    let src = fs::read_to_string(input).unwrap_or_else(|e| fail(format!("{input}: {e}")));
    let module = naga::front::wgsl::parse_str(&src).unwrap_or_else(|e| fail(e.emit_to_string_with_path(&src, input)));
    let info = naga::valid::Validator::new(naga::valid::ValidationFlags::all(), naga::valid::Capabilities::all())
        .validate(&module)
        .unwrap_or_else(|e| fail(e.emit_to_string_with_path(&src, input)));

    let mut constants = naga::back::PipelineConstants::default();
    for a in &args[2..] {
        let (k, v) = a.split_once('=').unwrap_or_else(|| fail(format!("expected NAME=value, got {a}")));
        let v = match v {
            "true" => 1.0,
            "false" => 0.0,
            v => v.parse().unwrap_or_else(|_| fail(format!("{k}: {v} is not a number"))),
        };
        if module.overrides.iter().any(|(_, o)| o.name.as_deref() == Some(k)) {
            constants.insert(k.to_string(), v);
        }
    }

    let unchecked = BoundsCheckPolicy::Unchecked;
    let options = spv::Options {
        lang_version: (1, 3),
        flags: spv::WriterFlags::ADJUST_COORDINATE_SPACE | spv::WriterFlags::DEBUG,
        bounds_check_policies: BoundsCheckPolicies { index: unchecked, buffer: unchecked, image_load: unchecked, binding_array: unchecked },
        zero_initialize_workgroup_memory: spv::ZeroInitializeWorkgroupMemoryMode::None,
        force_loop_bounding: false,
        ..Default::default()
    };

    let mut entries = Vec::new();
    for ep in &module.entry_points {
        let name = ep.name.clone();
        let (m, i) = naga::back::pipeline_constants::process_overrides(&module, &info, Some((ep.stage, &name)), &constants)
            .unwrap_or_else(|e| fail(format!("{input}: {name}: {e}")));
        let (mut m, i) = (m.into_owned(), i.into_owned());
        let idx = m.entry_points.iter().position(|e| e.name == name && e.stage == ep.stage).unwrap();
        let used = i.get_entry_point(idx);
        let mut binds = Vec::new();
        let mut push = 0;
        for (h, g) in m.global_variables.iter() {
            if used[h].is_empty() {
                continue;
            }
            let ty = &m.types[g.ty].inner;
            if g.space == AddressSpace::Immediate {
                push = ty.size(m.to_ctx());
            }
            let Some(b) = &g.binding else { continue };
            let rw = |a: StorageAccess| if a.contains(StorageAccess::STORE) { "rw" } else { "r" };
            let (kind, detail) = match (g.space, ty) {
                (AddressSpace::Uniform, _) => ("uniform", String::new()),
                (AddressSpace::Storage { access }, _) => ("storage", rw(access).to_string()),
                (_, TypeInner::Sampler { comparison }) => ("sampler", if *comparison { "compare".into() } else { String::new() }),
                (_, TypeInner::Image { class: ImageClass::Storage { format, .. }, .. }) => ("image", format!("{format:?}").to_lowercase()),
                (_, TypeInner::Image { class: ImageClass::Depth { .. }, .. }) => ("texture", "depth".into()),
                (_, TypeInner::Image { .. }) => ("texture", String::new()),
                _ => ("other", String::new()),
            };
            binds.push(format!(
                "{{\"set\":{},\"binding\":{},\"name\":\"{}\",\"kind\":\"{kind}\",\"detail\":\"{detail}\"}}",
                b.group, b.binding, g.name.as_deref().unwrap_or("")
            ));
        }
        let wg = m.entry_points[idx].workgroup_size;
        m.entry_points[idx].name = "main".into();
        let pipeline = spv::PipelineOptions { shader_stage: ep.stage, entry_point: "main".into() };
        // two entry points may not share a name, so the others have to go
        let keep = m.entry_points.swap_remove(idx);
        m.entry_points.clear();
        m.entry_points.push(keep);
        let i = naga::valid::Validator::new(naga::valid::ValidationFlags::all(), naga::valid::Capabilities::all())
            .validate(&m)
            .unwrap_or_else(|e| fail(format!("{input}: {name}: {e:?}")));
        let words = spv::write_vec(&m, &i, &options, Some(&pipeline)).unwrap_or_else(|e| fail(format!("{input}: {name}: {e}")));
        let bytes: Vec<u8> = words.iter().flat_map(|w| w.to_le_bytes()).collect();
        let file = format!("{out}.{name}.spv");
        fs::write(&file, bytes).unwrap_or_else(|e| fail(format!("{file}: {e}")));
        let stage = match ep.stage {
            ShaderStage::Vertex => "vertex",
            ShaderStage::Fragment => "fragment",
            ShaderStage::Compute => "compute",
            _ => "other",
        };
        entries.push(format!(
            "{{\"name\":\"{name}\",\"stage\":\"{stage}\",\"workgroup\":[{},{},{}],\"push\":{push},\"bindings\":[{}]}}",
            wg[0], wg[1], wg[2], binds.join(",")
        ));
    }
    let file = format!("{out}.json");
    fs::write(&file, format!("{{\"entries\":[{}]}}\n", entries.join(",\n"))).unwrap_or_else(|e| fail(format!("{file}: {e}")));
}
