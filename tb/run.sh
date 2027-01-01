#!/bin/sh
# Simulate native video, scanout, OSD and bootstrap with Icarus Verilog. Every
# test is its own simulation, so they run side by side, one per CPU: more would
# eat into the per-simulation time limit. JOBS overrides the count.
set -e
cd "$(dirname "$0")"

out=../test-output/rtl
mkdir -p "$out"
rm -f "$out"/*.log "$out"/*.status

names=""
started=0
jobs=${JOBS:-$(nproc)}
PLUSARGS=""

# run_test <top> <name> [-D flags and sources...]
run_test() {
	top=$1
	name=$2
	shift 2
	if ! iverilog -g2012 -I ../sys -s "$top" -o "$out/$name.vvp" "$@" >"$out/$name.log" 2>&1; then
		# Reported with the rest, once what is already running is done.
		echo "compilation failed" >>"$out/$name.log"
		echo 1 >"$out/$name.status"
		started=$((started + 1))
		names="$names $name"
		return
	fi
	while [ $((started - $(find "$out" -name '*.status' | wc -l))) -ge "$jobs" ]; do
		sleep 0.2
	done
	started=$((started + 1))
	names="$names $name"
	(
		status=0
		# shellcheck disable=SC2086
		timeout 1800 vvp "$out/$name.vvp" $PLUSARGS >>"$out/$name.log" 2>&1 || status=$?
		echo "$status" >"$out/$name.status"
	) &
}

# Split so each run stays inside the 1800 s wall clock at the 54 MHz video
# clock: phases 1-5, phases 6-9 and the 16:9 rasters.
# The longest go first, so nothing waits on them at the end.
for part in "" READER_TB_PART2 READER_TB_WIDE; do
	run_test native_video_reader_tb "native_video_reader_tb$part" ${part:+"-D$part=1"} \
		../rtl/native_video_timing.sv ../rtl/native_video_reader.sv \
		../rtl/native_video_top.sv dcfifo_sim.sv native_video_reader_tb.sv
done

run_test bootstrap_video_tb bootstrap_video_tb \
	../sys/mister_magik_bootstrap_black.sv ../rtl/zaparoo_bootstrap_video.sv \
	bootstrap_video_tb.sv

run_test snow_phase_tb snow_phase_tb ../rtl/zaparoo_snow_phase.sv snow_phase_tb.sv

run_test snow_noise_tb snow_noise_tb ../rtl/zaparoo_snow_noise.sv snow_noise_tb.sv

run_test snow_enable_tb snow_enable_tb ../rtl/zaparoo_snow_enable.sv snow_enable_tb.sv

run_test pixel_enable_tb pixel_enable_tb ../rtl/zaparoo_pixel_enable.sv pixel_enable_tb.sv

run_test scanout_tb scanout_tb \
	../sys/mister_magik_vblank_latch.sv ../sys/mister_magik_latch_sys_top_bridge.sv \
	scanout_tb.sv

for part in "" TIMING_TB_WIDE; do
	run_test native_video_timing_tb "native_video_timing_tb$part" ${part:+"-D$part=1"} \
		../rtl/native_video_timing.sv native_video_timing_tb.sv
done

run_test hsize_map_tb hsize_map_tb ../rtl/zaparoo_hsize_map.sv hsize_map_tb.sv

run_test hretime_tb hretime_tb ../rtl/zaparoo_hretime.sv hretime_tb.sv

run_test hretime_480i_tb hretime_480i_tb ../rtl/zaparoo_hretime.sv hretime_480i_tb.sv

run_test hretime_480i_tb hretime_wide_tb -DWIDE=1 ../rtl/zaparoo_hretime.sv hretime_480i_tb.sv

# Upright and rotated OSD in each mode; rotation 3 mirrors 1.
for job in 0-0 0-1 1-0 1-1 1-3 2-0 2-1 3-0 3-1 4-0 4-1; do
	PLUSARGS="+mode=${job%-*} +rot=${job#*-}"
	run_test osd_tb "osd_tb-$job" -DMENU_CORE=1 ../sys/osd.v osd_tb.sv
done
PLUSARGS=""

wait
failed=""
for name in $names; do
	echo "=== $name ==="
	cat "$out/$name.log"
	[ "$(cat "$out/$name.status")" = 0 ] || failed="$failed $name"
done
if [ -n "$failed" ]; then
	echo "FAILED:$failed"
	exit 1
fi
echo "All simulations passed."
