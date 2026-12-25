#ifndef VZ_POWER_LIFECYCLE_H
#define VZ_POWER_LIFECYCLE_H

#include <stdbool.h>
#include <stdint.h>

typedef enum {
    VZPowerStateRunning = 0,
    VZPowerStatePauseScheduled = 1,
    VZPowerStatePausing = 2,
    VZPowerStatePaused = 3,
    VZPowerStateResuming = 4,
} VZPowerState;

typedef enum {
    VZPowerActionNone = 0,
    VZPowerActionSchedulePause = 1,
    VZPowerActionCancelScheduledPause = 2,
    VZPowerActionPauseNow = 3,
    VZPowerActionResumeNow = 4,
} VZPowerAction;

typedef struct {
    VZPowerState state;
    uint64_t generation;
    bool resumePending;
    bool pausePending;
} VZPowerStateMachine;

static inline void VZPowerStateMachineReset(VZPowerStateMachine *sm)
{
    if (!sm) return;
    sm->state = VZPowerStateRunning;
    sm->generation++;
    sm->resumePending = false;
    sm->pausePending = false;
}

static inline VZPowerAction VZPowerStateMachineOnUnavailable(
    VZPowerStateMachine *sm, bool autoPauseEnabled, bool vmRunning, bool canPause)
{
    if (!sm || !autoPauseEnabled || !vmRunning)
        return VZPowerActionNone;
    switch (sm->state) {
    case VZPowerStateRunning:
        if (!canPause)
            return VZPowerActionNone;
        sm->state = VZPowerStatePauseScheduled;
        sm->generation++;
        sm->resumePending = false;
        sm->pausePending = false;
        return VZPowerActionSchedulePause;
    case VZPowerStatePauseScheduled:
    case VZPowerStatePaused:
        return VZPowerActionNone;
    case VZPowerStatePausing:
        sm->resumePending = false;
        return VZPowerActionNone;
    case VZPowerStateResuming:
        sm->pausePending = true;
        return VZPowerActionNone;
    }
    return VZPowerActionNone;
}

static inline VZPowerAction VZPowerStateMachineOnGraceTimerFired(
    VZPowerStateMachine *sm, uint64_t expectedGeneration,
    bool autoPauseEnabled, bool stillUnavailable, bool canPause)
{
    if (!sm || sm->generation != expectedGeneration ||
        sm->state != VZPowerStatePauseScheduled)
        return VZPowerActionNone;
    if (!autoPauseEnabled || !stillUnavailable || !canPause) {
        sm->state = VZPowerStateRunning;
        return VZPowerActionNone;
    }
    sm->state = VZPowerStatePausing;
    sm->resumePending = false;
    sm->pausePending = false;
    return VZPowerActionPauseNow;
}

static inline VZPowerAction VZPowerStateMachineOnAvailable(
    VZPowerStateMachine *sm, bool canResume)
{
    if (!sm) return VZPowerActionNone;
    switch (sm->state) {
    case VZPowerStateRunning:
        return VZPowerActionNone;
    case VZPowerStatePauseScheduled:
        sm->state = VZPowerStateRunning;
        sm->generation++;
        sm->pausePending = false;
        return VZPowerActionCancelScheduledPause;
    case VZPowerStatePausing:
        sm->resumePending = true;
        sm->pausePending = false;
        return VZPowerActionNone;
    case VZPowerStatePaused:
        if (!canResume) {
            sm->state = VZPowerStateRunning;
            return VZPowerActionNone;
        }
        sm->state = VZPowerStateResuming;
        sm->resumePending = false;
        sm->pausePending = false;
        return VZPowerActionResumeNow;
    case VZPowerStateResuming:
        sm->pausePending = false;
        return VZPowerActionNone;
    }
    return VZPowerActionNone;
}

static inline VZPowerAction VZPowerStateMachineOnPauseCompleted(
    VZPowerStateMachine *sm, uint64_t expectedGeneration,
    bool succeeded, bool canResume)
{
    if (!sm || sm->generation != expectedGeneration ||
        sm->state != VZPowerStatePausing)
        return VZPowerActionNone;
    if (!succeeded) {
        sm->state = VZPowerStateRunning;
        sm->resumePending = false;
        sm->pausePending = false;
        return VZPowerActionNone;
    }
    sm->state = VZPowerStatePaused;
    if (sm->resumePending) {
        sm->resumePending = false;
        if (canResume) {
            sm->state = VZPowerStateResuming;
            return VZPowerActionResumeNow;
        }
        sm->state = VZPowerStateRunning;
    }
    return VZPowerActionNone;
}

static inline VZPowerAction VZPowerStateMachineOnResumeCompleted(
    VZPowerStateMachine *sm, uint64_t expectedGeneration,
    bool succeeded, bool autoPauseEnabled, bool canPause)
{
    if (!sm || sm->generation != expectedGeneration ||
        sm->state != VZPowerStateResuming)
        return VZPowerActionNone;
    if (!succeeded) {
        sm->state = VZPowerStatePaused;
        sm->pausePending = false;
        return VZPowerActionNone;
    }
    sm->state = VZPowerStateRunning;
    if (sm->pausePending && autoPauseEnabled && canPause) {
        sm->pausePending = false;
        sm->state = VZPowerStatePauseScheduled;
        sm->generation++;
        return VZPowerActionSchedulePause;
    }
    sm->pausePending = false;
    return VZPowerActionNone;
}

#endif
