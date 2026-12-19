use java_manager::{JavaInfo, JavaRunner};
use std::time::Instant;

fn spawn_watchdog() {
    std::thread::spawn(|| {
        std::thread::sleep(std::time::Duration::from_secs(5));
        println!("WATCHDOG: still blocked after 5s (deadlock reproduced)");
        std::process::exit(124);
    });
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    if args.len() < 2 {
        eprintln!("usage: jm-linux-verify <mode> [java_home]");
        std::process::exit(2);
    }

    let mode = args[1].as_str();

    if mode == "search" {
        let v = java_manager::full_search().unwrap();
        println!("total={}", v.len());
        for j in &v {
            let s = j.java_home.display().to_string();
            if s.contains(".minecraft") {
                println!("MC:{}", s);
            }
        }
        return;
    }

    if args.len() < 3 {
        eprintln!("mode {} requires a JAVA_HOME argument", mode);
        std::process::exit(2);
    }
    let home = args[2].clone();
    let info = JavaInfo::new(home).expect("JavaInfo::new failed");

    match mode {
        "flood" => {
            spawn_watchdog();
            let start = Instant::now();
            let r = info.execute_with_error("-version");
            println!("returned {:?} after {:?}", r, start.elapsed());
        }
        "flooderr" => {
            spawn_watchdog();
            let start = Instant::now();
            let r = info.execute_with_output("-version");
            println!("returned {:?} after {:?}", r, start.elapsed());
        }
        "signal" => {
            let r = info.execute("-version");
            println!("returned {:?}", r);
        }
        "signal_runner" => {
            let r = JavaRunner::new().java(info).main_class("X").execute();
            println!("returned {:?}", r);
        }
        "signal_real" => {
            let r = info.execute("-cp . SignalApp");
            println!("returned {:?}", r);
        }
        "signal_runner_real" => {
            let r = JavaRunner::new().java(info).main_class("SignalApp").execute();
            println!("returned {:?}", r);
        }
        "nonutf8_real" => {
            let r = info.execute_with_output("-cp . NonUtf8App");
            println!("returned {:?}", r);
        }
        "overflow" => {
            let r = JavaRunner::new()
                .java(info)
                .max_memory(usize::MAX)
                .main_class("X")
                .execute();
            println!("returned {:?}", r);
        }
        other => {
            eprintln!("unknown mode: {}", other);
            std::process::exit(2);
        }
    }
}
