# build_hdmi480.tcl: compile the 480p HDMI build, one fitter seed after another until timing is met.
#   quartus_sh -t tools/build_hdmi480.tcl [seed ...]        (from the repository's folder; default 22 1 2 3 4 5 6 7)
# The first seed whose worst setup and hold slacks are not negative is copied to AtomiswaveHDMI_<date>.rbf. Each seed's
# fit and timing summaries are kept in hdmi480_seeds/.
load_package flow
set seeds $quartus(args)
if {[llength $seeds] == 0} { set seeds {22 1 2 3 4 5 6 7} }
file mkdir hdmi480_seeds
set done 0
foreach seed $seeds {
	project_open AtomiswaveHDMI -revision AtomiswaveHDMI
	set_global_assignment -name SEED $seed
	export_assignments
	set failed [catch {execute_flow -compile} msg]
	project_close
	if {$failed} { puts "seed $seed: the compilation failed: $msg"; continue }
	set dir [expr {[file exists output_files/AtomiswaveHDMI.rbf] ? "output_files" : "."}]
	foreach r {fit sta} { file copy -force $dir/AtomiswaveHDMI.$r.summary hdmi480_seeds/seed$seed.$r.summary }
	set f [open $dir/AtomiswaveHDMI.sta.summary]; set txt [read $f]; close $f
	set worst 999.0
	foreach {all slack} [regexp -all -inline {Slack\s*:\s*(-?[0-9.]+)} $txt] { if {$slack < $worst} { set worst $slack } }
	puts "seed $seed: worst slack $worst ns"
	file copy -force $dir/AtomiswaveHDMI.rbf hdmi480_seeds/seed$seed.rbf
	if {$worst >= 0} {
		set out "AtomiswaveHDMI_[clock format [clock seconds] -format %Y%m%d].rbf"
		file copy -force $dir/AtomiswaveHDMI.rbf $out
		puts "timing met: $out"
		set done 1
		break
	}
}
if {!$done} { puts "no seed met timing: see hdmi480_seeds/ (do not take a build with negative slack for a good one)" }
