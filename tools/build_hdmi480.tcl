# build_hdmi480.tcl: compile the 480p HDMI build, one fitter seed after another until timing is met.
#   quartus_sh -t tools/build_hdmi480.tcl [seed ...]        (from the repository's folder; default 5 1 2 3 4 5 6 7)
# The first seed whose worst setup and hold slacks are not negative is copied to NaomiHDMI_<date>.rbf. Each seed's
# fit and timing summaries are kept in hdmi480_seeds/.
load_package flow
set seeds $quartus(args)
if {[llength $seeds] == 0} { set seeds {5 1 2 3 4 6 7 8} }
file mkdir hdmi480_seeds
set done 0
foreach seed $seeds {
	project_open NaomiHDMI -revision NaomiHDMI
	set_global_assignment -name SEED $seed
	export_assignments
	set failed [catch {execute_flow -compile} msg]
	project_close
	if {$failed} { puts "seed $seed: the compilation failed: $msg"; continue }
	set dir [expr {[file exists output_files/NaomiHDMI.rbf] ? "output_files" : "."}]
	foreach r {fit sta} { file copy -force $dir/NaomiHDMI.$r.summary hdmi480_seeds/seed$seed.$r.summary }
	set f [open $dir/NaomiHDMI.sta.summary]; set txt [read $f]; close $f
	set worst 999.0
	foreach {all slack} [regexp -all -inline {Slack\s*:\s*(-?[0-9.]+)} $txt] { if {$slack < $worst} { set worst $slack } }
	puts "seed $seed: worst slack $worst ns"
	file copy -force $dir/NaomiHDMI.rbf hdmi480_seeds/seed$seed.rbf
	if {$worst >= 0} {
		set out "NaomiHDMI_[clock format [clock seconds] -format %Y%m%d].rbf"
		file copy -force $dir/NaomiHDMI.rbf $out
		puts "timing met: $out"
		set done 1
		break
	}
}
if {!$done} { puts "no seed met timing: see hdmi480_seeds/ (do not take a build with negative slack for a good one)" }
