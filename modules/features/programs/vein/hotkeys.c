// Registers Vein's keybinds with a xx-hotkey-v1 compatible Wayland compositor, only while Path of Exile 2
// is the activated/last activated window. This is a temporary solution until I get around to contributing
// this functionality upstream to Vein (which currently only supports Hyprland).

#include "wlr-foreign-toplevel-management-unstable-v1-client-protocol.h"
#include "xx-hotkey-v1-client-protocol.h"
#include <err.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>
#include <wayland-client.h>

#define CTRL XX_HOTKEY_MANAGER_V1_MODIFIERS_CTRL
#define ALT XX_HOTKEY_MANAGER_V1_MODIFIERS_ALT

static const char GAME_APP_ID[] = "steam_app_2694490";

struct keybind {
	uint32_t mods;
	uint32_t keysym;
	const char *trigger;
};

// XKB key symbols of Latin-1 characters are their character codes.
static const struct keybind KEYBINDS[] = {
	{.mods = CTRL,       .keysym = ' ', .trigger = "item-search"       },
	{.mods = CTRL,       .keysym = 'd', .trigger = "price-check"       },
	{.mods = CTRL | ALT, .keysym = 'd', .trigger = "price-check-locked"},
	{.mods = CTRL | ALT, .keysym = 's', .trigger = "settings"          },
};

#define KEYBINDS_COUNT (sizeof KEYBINDS / sizeof KEYBINDS[0])

struct window {
	bool is_active;
	bool is_game;
};

static struct {
	struct window *owner;
	struct sockaddr_un vein_socket;
	struct xx_hotkey_manager_v1 *hotkey_manager;
	struct xx_hotkey_v1 *hotkeys[KEYBINDS_COUNT];
	uint32_t toplevel_manager_id;
} state = {
	.vein_socket = {.sun_family = AF_UNIX},
};

static void on_hotkey_bound(void *data, struct xx_hotkey_v1 *hotkey) {}

static void on_hotkey_denied(void *data, struct xx_hotkey_v1 *hotkey, uint32_t reason, const char *message) {
	const struct keybind *keybind = data;

	warnx("denied %s (reason %u) %s", keybind->trigger, reason, message);
}

static void on_hotkey_revoked(void *data, struct xx_hotkey_v1 *hotkey, const char *message) {
	const struct keybind *keybind = data;

	warnx("revoked %s %s", keybind->trigger, message);
}

static void on_hotkey_triggered(void *data, struct xx_hotkey_v1 *hotkey, uint32_t serial, uint32_t time) {
	const struct keybind *keybind = data;

	char line[32];
	snprintf(line, sizeof line, "%s\n", keybind->trigger);

	int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
	const struct sockaddr *address = (const struct sockaddr *)&state.vein_socket;

	bool failed = connect(fd, address, sizeof state.vein_socket) == -1 ||
	              send(fd, line, strlen(line), MSG_NOSIGNAL) == -1;

	if (failed) {
		warn("%s", state.vein_socket.sun_path);
	}

	close(fd);
}

static void on_hotkey_released(void *data, struct xx_hotkey_v1 *hotkey, uint32_t serial, uint32_t time) {}

static const struct xx_hotkey_v1_listener HOTKEY_LISTENER = {
	.bound = on_hotkey_bound,
	.denied = on_hotkey_denied,
	.revoked = on_hotkey_revoked,
	.triggered = on_hotkey_triggered,
	.released = on_hotkey_released,
};

static void create_hotkeys(struct window *window) {
	if (state.owner == NULL) {
		for (size_t i = 0; i < KEYBINDS_COUNT; i++) {
			const struct keybind *keybind = &KEYBINDS[i];
			struct xx_hotkey_v1 *hotkey = xx_hotkey_manager_v1_create_hotkey(state.hotkey_manager);

			xx_hotkey_v1_add_listener(hotkey, &HOTKEY_LISTENER, (void *)keybind);
			xx_hotkey_v1_set_key_trigger(hotkey, keybind->keysym, keybind->mods);
			xx_hotkey_v1_commit(hotkey);

			state.hotkeys[i] = hotkey;
		}
	}

	state.owner = window;
}

static void destroy_hotkeys(void) {
	if (state.owner == NULL) {
		return;
	}

	for (size_t i = 0; i < KEYBINDS_COUNT; i++) {
		xx_hotkey_v1_destroy(state.hotkeys[i]);
	}

	state.owner = NULL;
}

static void on_toplevel_title(void *data, struct zwlr_foreign_toplevel_handle_v1 *handle, const char *title) {}

static void on_toplevel_app_id(void *data, struct zwlr_foreign_toplevel_handle_v1 *handle, const char *app_id) {
	struct window *window = data;

	window->is_game = strcmp(app_id, GAME_APP_ID) == 0;
}

static void on_toplevel_state(void *data, struct zwlr_foreign_toplevel_handle_v1 *handle, struct wl_array *flags) {
	struct window *window = data;

	window->is_active = false;

	uint32_t *flag;
	wl_array_for_each(flag, flags) {
		if (*flag == ZWLR_FOREIGN_TOPLEVEL_HANDLE_V1_STATE_ACTIVATED) {
			window->is_active = true;
		}
	}
}

static void on_toplevel_done(void *data, struct zwlr_foreign_toplevel_handle_v1 *handle) {
	struct window *window = data;

	if (!window->is_active) {
		return;
	}

	if (window->is_game) {
		create_hotkeys(window);
	} else {
		destroy_hotkeys();
	}
}

static void on_toplevel_closed(void *data, struct zwlr_foreign_toplevel_handle_v1 *handle) {
	struct window *window = data;

	if (window == state.owner) {
		destroy_hotkeys();
	}

	zwlr_foreign_toplevel_handle_v1_destroy(handle);
	free(window);
}

static const struct zwlr_foreign_toplevel_handle_v1_listener TOPLEVEL_LISTENER = {
	.title = on_toplevel_title,
	.app_id = on_toplevel_app_id,
	.state = on_toplevel_state,
	.done = on_toplevel_done,
	.closed = on_toplevel_closed,
};

static void on_manager_toplevel(
	void *data,
	struct zwlr_foreign_toplevel_manager_v1 *manager,
	struct zwlr_foreign_toplevel_handle_v1 *handle
) {
	struct window *window = calloc(1, sizeof *window);

	zwlr_foreign_toplevel_handle_v1_add_listener(handle, &TOPLEVEL_LISTENER, window);
}

static void on_manager_finished(void *data, struct zwlr_foreign_toplevel_manager_v1 *manager) {}

static const struct zwlr_foreign_toplevel_manager_v1_listener MANAGER_LISTENER = {
	.toplevel = on_manager_toplevel,
	.finished = on_manager_finished,
};

static void on_registry_global(
	void *data,
	struct wl_registry *registry,
	uint32_t name,
	const char *interface,
	uint32_t version
) {
	if (strcmp(interface, xx_hotkey_manager_v1_interface.name) == 0) {
		state.hotkey_manager = wl_registry_bind(registry, name, &xx_hotkey_manager_v1_interface, 1);
	}

	if (strcmp(interface, zwlr_foreign_toplevel_manager_v1_interface.name) == 0) {
		state.toplevel_manager_id = name;
	}
}

static void on_registry_global_remove(void *data, struct wl_registry *registry, uint32_t name) {}

static const struct wl_registry_listener REGISTRY_LISTENER = {
	.global = on_registry_global,
	.global_remove = on_registry_global_remove,
};

int main(void) {
	const char *runtime_dir = getenv("XDG_RUNTIME_DIR");
	if (runtime_dir == NULL) {
		errx(1, "XDG_RUNTIME_DIR is not set");
	}

	snprintf(state.vein_socket.sun_path, sizeof state.vein_socket.sun_path, "%s/vein.sock", runtime_dir);

	struct wl_display *display = wl_display_connect(NULL);
	if (display == NULL) {
		err(1, "wl_display_connect");
	}

	struct wl_registry *registry = wl_display_get_registry(display);
	wl_registry_add_listener(registry, &REGISTRY_LISTENER, NULL);
	if (wl_display_roundtrip(display) == -1) {
		err(1, "wl_display_roundtrip");
	}

	if (state.hotkey_manager == NULL) {
		errx(1, "compositor does not advertise xx-hotkey-v1");
	}

	if (state.toplevel_manager_id == 0) {
		errx(1, "compositor does not advertise wlr-foreign-toplevel-management");
	}

	struct zwlr_foreign_toplevel_manager_v1 *toplevel_manager = wl_registry_bind(
		registry, state.toplevel_manager_id, &zwlr_foreign_toplevel_manager_v1_interface, 1
	);
	zwlr_foreign_toplevel_manager_v1_add_listener(toplevel_manager, &MANAGER_LISTENER, NULL);

	while (wl_display_dispatch(display) != -1) {}

	err(1, "wl_display_dispatch");
}
