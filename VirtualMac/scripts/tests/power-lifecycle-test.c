#include <assert.h>
#include <stdio.h>
#include "../../vz/host/VZPowerLifecycle.h"

int main(void) {
    VZPowerStateMachine sm = {0};

    // 1. Auto-pause disabled: never pauses
    assert(VZPowerStateMachineOnUnavailable(&sm, false, true, true) == VZPowerActionNone);
    assert(sm.state == VZPowerStateRunning);

    // 2. Lock -> quick unlock before grace timer: cancels scheduled pause
    assert(VZPowerStateMachineOnUnavailable(&sm, true, true, true) == VZPowerActionSchedulePause);
    assert(sm.state == VZPowerStatePauseScheduled);
    uint64_t gen1 = sm.generation;
    assert(VZPowerStateMachineOnAvailable(&sm, true) == VZPowerActionCancelScheduledPause);
    assert(sm.state == VZPowerStateRunning);
    // Stale timer must be ignored
    assert(VZPowerStateMachineOnGraceTimerFired(&sm, gen1, true, true, true) == VZPowerActionNone);
    assert(sm.state == VZPowerStateRunning);

    // 3. Normal lock -> grace -> pause -> unlock -> resume
    assert(VZPowerStateMachineOnUnavailable(&sm, true, true, true) == VZPowerActionSchedulePause);
    uint64_t gen2 = sm.generation;
    assert(VZPowerStateMachineOnGraceTimerFired(&sm, gen2, true, true, true) == VZPowerActionPauseNow);
    assert(sm.state == VZPowerStatePausing);
    assert(VZPowerStateMachineOnPauseCompleted(&sm, gen2, true, true) == VZPowerActionNone);
    assert(sm.state == VZPowerStatePaused);
    assert(VZPowerStateMachineOnAvailable(&sm, true) == VZPowerActionResumeNow);
    assert(sm.state == VZPowerStateResuming);
    assert(VZPowerStateMachineOnResumeCompleted(&sm, gen2, true, true, true) == VZPowerActionNone);
    assert(sm.state == VZPowerStateRunning);

    // 4. Unlock arrives while pause is in flight -> resumes immediately on pause completion
    assert(VZPowerStateMachineOnUnavailable(&sm, true, true, true) == VZPowerActionSchedulePause);
    uint64_t gen3 = sm.generation;
    assert(VZPowerStateMachineOnGraceTimerFired(&sm, gen3, true, true, true) == VZPowerActionPauseNow);
    assert(VZPowerStateMachineOnAvailable(&sm, true) == VZPowerActionNone);
    assert(sm.resumePending == true);
    assert(VZPowerStateMachineOnPauseCompleted(&sm, gen3, true, true) == VZPowerActionResumeNow);
    assert(sm.state == VZPowerStateResuming);
    assert(VZPowerStateMachineOnResumeCompleted(&sm, gen3, true, true, true) == VZPowerActionNone);
    assert(sm.state == VZPowerStateRunning);

    // 5. Lock arrives while resume is in flight -> re-schedules pause on resume completion
    assert(VZPowerStateMachineOnUnavailable(&sm, true, true, true) == VZPowerActionSchedulePause);
    uint64_t gen4 = sm.generation;
    assert(VZPowerStateMachineOnGraceTimerFired(&sm, gen4, true, true, true) == VZPowerActionPauseNow);
    assert(VZPowerStateMachineOnPauseCompleted(&sm, gen4, true, true) == VZPowerActionNone);
    assert(VZPowerStateMachineOnAvailable(&sm, true) == VZPowerActionResumeNow);
    assert(VZPowerStateMachineOnUnavailable(&sm, true, true, true) == VZPowerActionNone);
    assert(sm.pausePending == true);
    assert(VZPowerStateMachineOnResumeCompleted(&sm, gen4, true, true, true) == VZPowerActionSchedulePause);
    assert(sm.state == VZPowerStatePauseScheduled);

    // 6. Pause error recovers cleanly to Running
    uint64_t gen5 = sm.generation;
    assert(VZPowerStateMachineOnGraceTimerFired(&sm, gen5, true, true, true) == VZPowerActionPauseNow);
    assert(VZPowerStateMachineOnPauseCompleted(&sm, gen5, false, true) == VZPowerActionNone);
    assert(sm.state == VZPowerStateRunning);

    // 7. VM stop reset invalidates all in-flight generations
    assert(VZPowerStateMachineOnUnavailable(&sm, true, true, true) == VZPowerActionSchedulePause);
    uint64_t gen6 = sm.generation;
    VZPowerStateMachineReset(&sm);
    assert(sm.state == VZPowerStateRunning);
    assert(VZPowerStateMachineOnGraceTimerFired(&sm, gen6, true, true, true) == VZPowerActionNone);

    puts("PASS VZPowerLifecycle state machine (7 scenarios)");
    return 0;
}
