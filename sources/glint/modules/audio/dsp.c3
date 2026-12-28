module glint::modules::audio;

enum FilterMode : int
{
    LOW_PASS,
    HIGH_PASS,
}

struct OnePoleFilter
{
    FilterMode mode;
    float integrator_gain;
    float feedback_solve_gain;
    float integrator_state;
}

extern fn void filter_reset(OnePoleFilter* filter) @cname("gdsp_OnePoleFilter_reset");
extern fn bool filter_set_cutoff(OnePoleFilter* filter, float cutoff_hz, float sample_rate) @cname("gdsp_OnePoleFilter_set_cutoff");
extern fn float filter_process_sample(OnePoleFilter* filter, float sample) @cname("gdsp_OnePoleFilter_process_sample");
extern fn void filter_process(OnePoleFilter* filter, float* samples, usz count) @cname("gdsp_OnePoleFilter_process");
