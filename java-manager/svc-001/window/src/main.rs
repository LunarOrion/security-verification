use java_manager::{JavaInfo, JavaRunner};
use std::time::Instant;

fn main() {
    let args: Vec<String> = std::env::args().collect();
    if args.len() < 3 {
        eprintln!(
            "usage: jm-windows-verify <sanity|deadlock|nonutf8|overflow> <java-args>"
        );
        std::process::exit(2);
    }

    let mode = args[1].as_str();
    let java_args = args[2].as_str();
    let home = std::env::var("JAVA_HOME").expect("JAVA_HOME must be set");
    let info = JavaInfo::new(home).expect("JavaInfo::new(JAVA_HOME) failed");
    println!(
        "detected: name={} version={} java_home={}",
        info.name,
        info.version,
        info.java_home.display()
    );

    match mode {
        "sanity" => {
            let r = info.execute(java_args);
            println!("returned {:?}", r);
        }
        "deadlock" => {
            std::thread::spawn(|| {
                std::thread::sleep(std::time::Duration::from_secs(10));
                println!("WATCHDOG: still blocked after 10s (deadlock reproduced)");
                std::process::exit(124);
            });
            let start = Instant::now();
            let r = info.execute_with_error(java_args);
            println!("returned {:?} after {:?}", r, start.elapsed());
        }
        "nonutf8" => {
            let r = info.execute_with_output(java_args);
            println!("returned {:?}", r);
        }
        "overflow" => {
            let r = JavaRunner::new()
                .java(info)
                .max_memory(usize::MAX)
                .main_class("RawBytes")
                .execute();
            println!("returned {:?}", r);
        }
        other => {
            eprintln!("unknown mode: {}", other);
            std::process::exit(2);
        }
    }
}
