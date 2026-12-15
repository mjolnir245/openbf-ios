#ifndef BF_IPHONE_ENGINE_H
#define BF_IPHONE_ENGINE_H

#include <stdint.h>
#include <stdbool.h>

// One producer on the UIKit main thread, one owner of the engine thread.
// The Rust counterpart is in windowed/mobile.rs.
typedef struct {
    uint32_t width, height;
    uint32_t held, tapped, heldMenu, tappedMenu;
    float moveX, moveY, aimX, aimY;
    float yaw, pitch;
    float pointerX, pointerY, scroll;
    uint32_t flags, quickMatch;
} BFInput;

typedef struct {
    // Flight uses health for hull, shots for pilot fire, clip for nearest
    // enemy distance in meters (-1 if absent), and weapon for the craft index.
    // Flags bits 12..15 = space, landed, boosting, flying. Bits 16..19 and
    // 20..23 give enemy and incoming bearings (0 none, 1..6 ahead, behind,
    // left, right, above, below).
    uint64_t tick;
    uint32_t screen, flags;
    int32_t clip, reserve, secondary;
    uint32_t weapon, secondarySlot, shots;
    float health, x, y, z, yaw, pitch;
    uint32_t controls, controlSeat;
    uint8_t primaryAction, secondaryAction, nextAction, reloadAction;
    uint8_t useAction, stanceAction, jumpAction, zoomAction;
    uint8_t deployName[32];
} BFStatus;

void *bf_open(void *metalLayer, uint32_t width, uint32_t height);
typedef struct { uint32_t x, y, width, height; } BFCell;
// Four entries per array. Pixels are borrowed only during the callback.
// Host flags bits 2-3 select normal, saver, low power or thermal limits.
typedef void (*BFReceiveView)(void *context, uint32_t seat, uint32_t width, uint32_t height,
                              uint32_t stride, bool bgra, const uint8_t *pixels);
bool bf_frame(void *engine, const BFInput *input, BFStatus *status, BFCell *cells,
              uint32_t players, uint32_t captureMask, void *context, BFReceiveView receive);
// WAV data is borrowed only for this synchronous fallback call.
typedef bool (*BFMenuFallback)(void *context, const uint8_t *wav, uintptr_t length,
                               float gain, float pitch);
bool bf_menu_sound(void *engine, uint32_t cue, float idle, void *context, BFMenuFallback fallback);
bool bf_suspend(void *engine);
void bf_close(void *engine);
const char *bf_last_error(void);
#endif
