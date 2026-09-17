#define _GNU_SOURCE

#include <ctype.h>
#include <errno.h>
#include <limits.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>

#include <linux/input-event-codes.h>
#include <wayland-client.h>
#include <xkbcommon/xkbcommon.h>

#include "virtual-keyboard-unstable-v1-client-protocol.h"
#include "wlr-virtual-pointer-unstable-v1-client-protocol.h"

struct shim_state {
	struct wl_display *display;
	struct wl_registry *registry;
	struct wl_seat *seat;
	struct zwp_virtual_keyboard_manager_v1 *vk_manager;
	struct zwlr_virtual_pointer_manager_v1 *vp_manager;
	struct zwp_virtual_keyboard_v1 *vk;
	struct zwlr_virtual_pointer_v1 *vp;
	struct xkb_context *xkb_ctx;
	struct xkb_keymap *xkb_keymap;
	struct xkb_state *xkb_state;
};

static uint32_t timestamp_ms(void) {
	struct timespec ts;
	clock_gettime(CLOCK_MONOTONIC, &ts);
	return (uint32_t)((uint64_t)ts.tv_sec * 1000ULL +
			(uint64_t)ts.tv_nsec / 1000000ULL);
}

static void registry_handle_global(void *data, struct wl_registry *registry,
		uint32_t name, const char *interface, uint32_t version) {
	struct shim_state *state = data;

	if (strcmp(interface, wl_seat_interface.name) == 0) {
		if (!state->seat) {
			state->seat = wl_registry_bind(registry, name,
				&wl_seat_interface, 1);
		}
	} else if (strcmp(interface, zwp_virtual_keyboard_manager_v1_interface.name) == 0) {
		if (!state->vk_manager) {
			state->vk_manager = wl_registry_bind(registry, name,
				&zwp_virtual_keyboard_manager_v1_interface, 1);
		}
	} else if (strcmp(interface, zwlr_virtual_pointer_manager_v1_interface.name) == 0) {
		if (!state->vp_manager) {
			uint32_t ver = version < 2 ? version : 2;
			state->vp_manager = wl_registry_bind(registry, name,
				&zwlr_virtual_pointer_manager_v1_interface, ver);
		}
	}
}

static void registry_handle_global_remove(void *data,
		struct wl_registry *registry, uint32_t name) {
	(void)data;
	(void)registry;
	(void)name;
}

static const struct wl_registry_listener registry_listener = {
	.global = registry_handle_global,
	.global_remove = registry_handle_global_remove,
};

static int write_all(int fd, const void *buf, size_t len) {
	const uint8_t *p = buf;
	size_t written = 0;

	while (written < len) {
		ssize_t n = write(fd, p + written, len - written);
		if (n < 0) {
			if (errno == EINTR) {
				continue;
			}
			return -1;
		}
		written += (size_t)n;
	}
	return 0;
}

static int upload_keymap(struct shim_state *state) {
	char *keymap_str = xkb_keymap_get_as_string(state->xkb_keymap,
		XKB_KEYMAP_FORMAT_TEXT_V1);
	if (!keymap_str) {
		fprintf(stderr, "Failed to serialize XKB keymap\n");
		return -1;
	}

	size_t keymap_len = strlen(keymap_str) + 1;
	int fd = memfd_create("keymap", MFD_CLOEXEC);
	if (fd < 0) {
		perror("memfd_create");
		free(keymap_str);
		return -1;
	}

	if (write_all(fd, keymap_str, keymap_len) < 0) {
		perror("write keymap");
		close(fd);
		free(keymap_str);
		return -1;
	}
	free(keymap_str);

	if (lseek(fd, 0, SEEK_SET) < 0) {
		perror("lseek");
		close(fd);
		return -1;
	}

	zwp_virtual_keyboard_v1_keymap(state->vk,
		WL_KEYBOARD_KEYMAP_FORMAT_XKB_V1, fd, (uint32_t)keymap_len);
	close(fd);

	if (wl_display_roundtrip(state->display) < 0) {
		fprintf(stderr, "wl_display_roundtrip failed after keymap upload\n");
		return -1;
	}
	return 0;
}

static bool is_blank_tail(const char *s) {
	while (*s != '\0') {
		if (!isspace((unsigned char)*s)) {
			return false;
		}
		s++;
	}
	return true;
}

static void sync_xkb_modifiers(struct shim_state *state) {
	xkb_mod_mask_t depressed = xkb_state_serialize_mods(
		state->xkb_state, XKB_STATE_MODS_DEPRESSED);
	xkb_mod_mask_t latched = xkb_state_serialize_mods(
		state->xkb_state, XKB_STATE_MODS_LATCHED);
	xkb_mod_mask_t locked = xkb_state_serialize_mods(
		state->xkb_state, XKB_STATE_MODS_LOCKED);
	xkb_layout_index_t group = xkb_state_serialize_layout(
		state->xkb_state, XKB_STATE_LAYOUT_EFFECTIVE);

	zwp_virtual_keyboard_v1_modifiers(state->vk,
		depressed, latched, locked, group);
}

static int handle_key(struct shim_state *state, const char *args) {
	unsigned int code = 0;
	int val = 0;
	int consumed = 0;

	if (sscanf(args, "%u %d%n", &code, &val, &consumed) != 2 ||
			!is_blank_tail(args + consumed) ||
			(val != 0 && val != 1)) {
		return -1;
	}

	zwp_virtual_keyboard_v1_key(state->vk, timestamp_ms(), code,
		val ? WL_KEYBOARD_KEY_STATE_PRESSED : WL_KEYBOARD_KEY_STATE_RELEASED);

	enum xkb_state_component changed = xkb_state_update_key(
		state->xkb_state, code + 8, val ? XKB_KEY_DOWN : XKB_KEY_UP);
	if (changed & (XKB_STATE_MODS_DEPRESSED |
			XKB_STATE_MODS_LATCHED |
			XKB_STATE_MODS_LOCKED |
			XKB_STATE_MODS_EFFECTIVE |
			XKB_STATE_LAYOUT_DEPRESSED |
			XKB_STATE_LAYOUT_LATCHED |
			XKB_STATE_LAYOUT_LOCKED |
			XKB_STATE_LAYOUT_EFFECTIVE)) {
		sync_xkb_modifiers(state);
	}
	return 0;
}

static int handle_mod(struct shim_state *state, const char *args) {
	uint32_t depressed = 0, latched = 0, locked = 0, group = 0;
	int consumed = 0;

	if (sscanf(args, "%u %u %u %u%n", &depressed, &latched, &locked,
			&group, &consumed) != 4 ||
			!is_blank_tail(args + consumed)) {
		return -1;
	}

	xkb_state_update_mask(state->xkb_state, depressed, latched, locked,
		0, 0, group);
	zwp_virtual_keyboard_v1_modifiers(state->vk, depressed, latched,
		locked, group);
	return 0;
}

static int handle_motion(struct shim_state *state, const char *args) {
	long lx = 0, ly = 0, lw = 0, lh = 0;
	int consumed = 0;

	if (sscanf(args, "%ld %ld %ld %ld%n", &lx, &ly, &lw, &lh,
			&consumed) != 4 ||
			!is_blank_tail(args + consumed)) {
		return -1;
	}

	if (lw < 1) {
		lw = 1;
	}
	if (lh < 1) {
		lh = 1;
	}
	if (lx < 0) {
		lx = 0;
	} else if (lx > lw) {
		lx = lw;
	}
	if (ly < 0) {
		ly = 0;
	} else if (ly > lh) {
		ly = lh;
	}

	zwlr_virtual_pointer_v1_motion_absolute(state->vp, timestamp_ms(),
		(uint32_t)lx, (uint32_t)ly, (uint32_t)lw, (uint32_t)lh);
	zwlr_virtual_pointer_v1_frame(state->vp);
	return 0;
}

static int handle_button(struct shim_state *state, const char *args) {
	unsigned int btn = 0;
	int val = 0;
	int consumed = 0;

	if (sscanf(args, "%u %d%n", &btn, &val, &consumed) != 2 ||
			!is_blank_tail(args + consumed) ||
			(val != 0 && val != 1)) {
		return -1;
	}

	uint32_t evdev_btn = 0;
	switch (btn) {
	case 1:
		evdev_btn = BTN_LEFT;
		break;
	case 2:
		evdev_btn = BTN_MIDDLE;
		break;
	case 3:
		evdev_btn = BTN_RIGHT;
		break;
	case 8:
		evdev_btn = BTN_SIDE;
		break;
	case 9:
		evdev_btn = BTN_EXTRA;
		break;
	case 4:
	case 5:
	case 6:
	case 7:
		if (val == 1) {
			uint32_t axis = (btn == 4 || btn == 5)
				? WL_POINTER_AXIS_VERTICAL_SCROLL
				: WL_POINTER_AXIS_HORIZONTAL_SCROLL;
			int32_t discrete = (btn == 4 || btn == 6) ? -1 : 1;
			wl_fixed_t value = wl_fixed_from_int(discrete * 15);
			zwlr_virtual_pointer_v1_axis_source(state->vp,
				WL_POINTER_AXIS_SOURCE_WHEEL);
			zwlr_virtual_pointer_v1_axis_discrete(state->vp,
				timestamp_ms(), axis, value, discrete);
			zwlr_virtual_pointer_v1_frame(state->vp);
		}
		return 0;
	default:
		return -1;
	}

	zwlr_virtual_pointer_v1_button(state->vp, timestamp_ms(), evdev_btn,
		val ? WL_POINTER_BUTTON_STATE_PRESSED : WL_POINTER_BUTTON_STATE_RELEASED);
	zwlr_virtual_pointer_v1_frame(state->vp);
	return 0;
}

static void cleanup(struct shim_state *state) {
	if (state->vp) {
		zwlr_virtual_pointer_v1_destroy(state->vp);
	}
	if (state->vk) {
		zwp_virtual_keyboard_v1_destroy(state->vk);
	}
	if (state->vp_manager) {
		zwlr_virtual_pointer_manager_v1_destroy(state->vp_manager);
	}
	if (state->vk_manager) {
		zwp_virtual_keyboard_manager_v1_destroy(state->vk_manager);
	}
	if (state->seat) {
		wl_seat_destroy(state->seat);
	}
	if (state->registry) {
		wl_registry_destroy(state->registry);
	}
	if (state->xkb_state) {
		xkb_state_unref(state->xkb_state);
	}
	if (state->xkb_keymap) {
		xkb_keymap_unref(state->xkb_keymap);
	}
	if (state->xkb_ctx) {
		xkb_context_unref(state->xkb_ctx);
	}
	if (state->display) {
		wl_display_disconnect(state->display);
	}
}

int main(void) {
	struct shim_state state = {0};
	int rc = 0;

	state.display = wl_display_connect(NULL);
	if (!state.display) {
		fprintf(stderr, "Failed to connect to Wayland display (WAYLAND_DISPLAY=%s)\n",
			getenv("WAYLAND_DISPLAY") ? getenv("WAYLAND_DISPLAY") : "(unset)");
		return 1;
	}

	state.registry = wl_display_get_registry(state.display);
	if (!state.registry) {
		fprintf(stderr, "Failed to get wl_registry\n");
		cleanup(&state);
		return 1;
	}

	wl_registry_add_listener(state.registry, &registry_listener, &state);
	if (wl_display_roundtrip(state.display) < 0) {
		fprintf(stderr, "Initial wl_display_roundtrip failed\n");
		cleanup(&state);
		return 1;
	}

	if (!state.seat || !state.vk_manager || !state.vp_manager) {
		fprintf(stderr, "Missing required Wayland globals:%s%s%s\n",
			state.seat ? "" : " wl_seat",
			state.vk_manager ? "" : " zwp_virtual_keyboard_manager_v1",
			state.vp_manager ? "" : " zwlr_virtual_pointer_manager_v1");
		cleanup(&state);
		return 1;
	}

	state.vk = zwp_virtual_keyboard_manager_v1_create_virtual_keyboard(
		state.vk_manager, state.seat);
	state.vp = zwlr_virtual_pointer_manager_v1_create_virtual_pointer(
		state.vp_manager, state.seat);
	if (!state.vk || !state.vp) {
		fprintf(stderr, "Failed to create virtual input devices\n");
		cleanup(&state);
		return 1;
	}

	state.xkb_ctx = xkb_context_new(XKB_CONTEXT_NO_FLAGS);
	if (!state.xkb_ctx) {
		fprintf(stderr, "Failed to create xkb_context\n");
		cleanup(&state);
		return 1;
	}

	state.xkb_keymap = xkb_keymap_new_from_names(state.xkb_ctx, NULL,
		XKB_KEYMAP_COMPILE_NO_FLAGS);
	if (!state.xkb_keymap) {
		fprintf(stderr, "Failed to create default xkb_keymap\n");
		cleanup(&state);
		return 1;
	}

	state.xkb_state = xkb_state_new(state.xkb_keymap);
	if (!state.xkb_state) {
		fprintf(stderr, "Failed to create xkb_state\n");
		cleanup(&state);
		return 1;
	}

	if (upload_keymap(&state) < 0) {
		cleanup(&state);
		return 1;
	}

	char *line = NULL;
	size_t cap = 0;
	ssize_t nread;

	while ((nread = getline(&line, &cap, stdin)) != -1) {
		while (nread > 0 && (line[nread - 1] == '\n' || line[nread - 1] == '\r')) {
			line[--nread] = '\0';
		}

		const char *p = line;
		while (*p != '\0' && isspace((unsigned char)*p)) {
			p++;
		}
		if (*p == '\0' || *p == '#') {
			continue;
		}

		char cmd[32];
		int pos = 0;
		if (sscanf(p, "%31s%n", cmd, &pos) != 1) {
			printf("ERR unknown command\n");
			fflush(stdout);
			continue;
		}
		const char *args = p + pos;

		int cmd_rc = 0;
		if (strcmp(cmd, "KEY") == 0) {
			cmd_rc = handle_key(&state, args);
		} else if (strcmp(cmd, "MOD") == 0) {
			cmd_rc = handle_mod(&state, args);
		} else if (strcmp(cmd, "MOTION") == 0) {
			cmd_rc = handle_motion(&state, args);
		} else if (strcmp(cmd, "BUTTON") == 0) {
			cmd_rc = handle_button(&state, args);
		} else if (strcmp(cmd, "SYNC") == 0) {
			if (!is_blank_tail(args)) {
				cmd_rc = -1;
			}
		} else {
			printf("ERR unknown command\n");
			fflush(stdout);
			continue;
		}

		if (cmd_rc < 0) {
			printf("ERR unknown command\n");
			fflush(stdout);
			continue;
		}

		if (wl_display_roundtrip(state.display) < 0) {
			fprintf(stderr, "wl_display_roundtrip failed\n");
			rc = 1;
			break;
		}
		printf("OK\n");
		fflush(stdout);
	}

	free(line);
	cleanup(&state);
	return rc;
}
