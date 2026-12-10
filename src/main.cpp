#include <SDL.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <zest.h>
#include <implementations/impl_imgui.h>
#include <imgui_impl_sdl2.h>

#ifdef ZEST_ENABLE_METAL
extern "C" void zest_PrepareMetalValidation(zest_device_init_flags flags);
#endif

typedef struct app_options_t {
	zest_bool use_d3d12;
	zest_bool use_metal;
	zest_bool backend_named;
	zest_bool validate;
	zest_bool validate_sync;
	int max_frames;				//0 runs until the window is closed
} app_options_t;

typedef struct template_app_t {
	zest_device device;
	zest_context context;
	zest_imgui_t imgui;
	zest_timer_t timer;
	app_options_t options;
} template_app_t;

zest_device_init_flags ValidationFlags(const app_options_t *options) {
	zest_device_init_flags flags = 0;
	if (options->validate) {
		flags |= zest_device_init_flag_enable_validation_layers | zest_device_init_flag_log_validation_errors_to_memory | zest_device_init_flag_log_validation_errors_to_console;
	}
	if (options->validate_sync) {
		flags |= zest_device_init_flag_enable_validation_layers_with_sync;
	}
	return flags;
}

app_options_t ParseOptions(int argc, char *argv[]) {
	app_options_t options = {};
#ifdef ZEST_ENABLE_D3D12
	options.use_d3d12 = ZEST_TRUE;
#endif
#ifdef ZEST_ENABLE_METAL
	options.use_metal = ZEST_TRUE;
#endif
	for (int argument_index = 1; argument_index != argc; ++argument_index) {
		if (strcmp(argv[argument_index], "--d3d12") == 0) {
			options.use_d3d12 = ZEST_TRUE;
			options.use_metal = ZEST_FALSE;
			options.backend_named = ZEST_TRUE;
		} else if (strcmp(argv[argument_index], "--vulkan") == 0) {
			options.use_d3d12 = ZEST_FALSE;
			options.use_metal = ZEST_FALSE;
			options.backend_named = ZEST_TRUE;
		} else if (strcmp(argv[argument_index], "--metal") == 0) {
			options.use_d3d12 = ZEST_FALSE;
			options.use_metal = ZEST_TRUE;
			options.backend_named = ZEST_TRUE;
		} else if (strcmp(argv[argument_index], "--validate") == 0) {
			options.validate = ZEST_TRUE;
		} else if (strcmp(argv[argument_index], "--validate-sync") == 0) {
			options.validate = ZEST_TRUE;
			options.validate_sync = ZEST_TRUE;
		} else if (strcmp(argv[argument_index], "--frames") == 0 && argument_index + 1 < argc) {
			options.max_frames = atoi(argv[++argument_index]);
		}
	}
#ifndef ZEST_ENABLE_D3D12
	if (options.use_d3d12) {
		printf("D3D12 is not compiled into this build\n");
		exit(1);
	}
#endif
#ifndef ZEST_ENABLE_VULKAN
	if (options.backend_named && !options.use_d3d12 && !options.use_metal) {
		printf("Vulkan is not compiled into this build\n");
		exit(1);
	}
#endif
#ifdef ZEST_ENABLE_METAL
	//Metal locks in validation settings when the process makes its first window
	if (options.use_metal) {
		zest_PrepareMetalValidation(ValidationFlags(&options));
	}
#else
	if (options.use_metal) {
		printf("Metal is not compiled into this build\n");
		exit(1);
	}
#endif
	return options;
}

zest_device CreateDevice(zest_window_data_t *window_data, app_options_t *options) {
	zest_device_init_flags flags = ValidationFlags(options);
	zest_device device = NULL;
#ifdef ZEST_ENABLE_D3D12
	if (options->use_d3d12) {
		device = zest_implsdl2_CreateD3D12Device(window_data, flags);
#ifdef ZEST_ENABLE_VULKAN
		if (!device && !options->backend_named) {
			printf("Could not create a D3D12 device, falling back to Vulkan\n");
			options->use_d3d12 = ZEST_FALSE;
		}
#endif
	}
#endif
#ifdef ZEST_ENABLE_METAL
	if (options->use_metal) {
		device = zest_implsdl2_CreateMetalDevice(window_data, flags);
#ifdef ZEST_ENABLE_VULKAN
		if (!device && !options->backend_named) {
			printf("Could not create a Metal device, falling back to Vulkan\n");
			options->use_metal = ZEST_FALSE;
		}
#endif
	}
#endif
#ifdef ZEST_ENABLE_VULKAN
	if (!options->use_d3d12 && !options->use_metal) {
		device = zest_implsdl2_CreateVulkanDevice(window_data, flags);
	}
#endif
	if (!device) {
		printf("Could not create a Zest device\n");
		return NULL;
	}
	if (zest_GetDevicePlatform(device) == zest_platform_vulkan) {
		//Third-party Vulkan implicit layers can log warnings during instance creation
		zest_ResetValidationErrors(device);
	}
	return device;
}

//SDL2 stores window IDs in viewport->PlatformHandle rather than SDL_Window pointers
void CreateSDLViewport(ImGuiViewport *viewport) {
	zest_imgui_viewport_t *app_viewport = (zest_imgui_viewport_t *)viewport->RendererUserData;
	ImGuiIO &io = ImGui::GetIO();
	zest_imgui_t *imgui = (zest_imgui_t *)io.UserData;
	zest_device device = zest_GetContextDevice(imgui->context);
	if (!app_viewport) {
		app_viewport = zest_imgui_AcquireViewport(device);
		viewport->RendererUserData = app_viewport;
	}

	zest_create_context_info_t create_info = zest_CreateContextInfo();
	zest_window_data_t window_handles = {};
	SDL_Window *sdl_window = SDL_GetWindowFromID((Uint32)(uintptr_t)viewport->PlatformHandle);
	window_handles.window_handle = sdl_window;
	window_handles.native_handle = viewport->PlatformHandleRaw;
	window_handles.width = (int)viewport->Size.x;
	window_handles.height = (int)viewport->Size.y;
	window_handles.window_sizes_callback = zest_imgui_GetWindowSizeCallback;
	window_handles.user_data = viewport;
	app_viewport->context = zest_CreateContext(device, &window_handles, &create_info);
	app_viewport->imgui = imgui;
	app_viewport->imgui_viewport = viewport;
}

void InitialiseImGuiSDL2(zest_device device, SDL_Window *window) {
	switch (zest_GetDevicePlatform(device)) {
		case zest_platform_d3d12: ImGui_ImplSDL2_InitForD3D(window); break;
		case zest_platform_metal: ImGui_ImplSDL2_InitForMetal(window); break;
		default: ImGui_ImplSDL2_InitForVulkan(window); break;
	}
}

void InitialiseImGui(template_app_t *app) {
	zest_imgui_Initialise(app->context, &app->imgui, zest_implsdl2_DestroyWindow);
	InitialiseImGuiSDL2(app->device, (SDL_Window *)zest_Window(app->context));

	ImGuiPlatformIO &platform_io = ImGui::GetPlatformIO();
	platform_io.Renderer_CreateWindow = CreateSDLViewport;

	zest_imgui_DarkStyle(&app->imgui);

	ImGuiIO &io = ImGui::GetIO();
	io.ConfigFlags |= ImGuiConfigFlags_DockingEnable;
	io.BackendFlags |= ImGuiBackendFlags_RendererHasViewports;

	app->timer = zest_CreateTimer(60);
	app->timer.accumulator = app->timer.update_tick_length;
}

int PollSDLEvents(zest_context context, SDL_Event *event) {
	int running = 1;
	while (SDL_PollEvent(event)) {
		ImGui_ImplSDL2_ProcessEvent(event);
		if (event->type == SDL_QUIT) {
			running = 0;
		}
		if (event->type == SDL_WINDOWEVENT && event->window.event == SDL_WINDOWEVENT_CLOSE && event->window.windowID == SDL_GetWindowID((SDL_Window *)zest_Window(context))) {
			running = 0;
		}
	}
	return running;
}

void MainLoop(template_app_t *app) {
	int running = 1;
	int frame = 0;
	SDL_Event event;

	while (running && (app->options.max_frames == 0 || frame < app->options.max_frames)) {
		++frame;
		running = PollSDLEvents(app->context, &event);

		zest_UpdateDevice(app->device);

		zest_StartTimerLoop(app->timer) {
			(void)pending_ticks;
			ImGui_ImplSDL2_NewFrame();
			ImGui::NewFrame();

			ImGui::DockSpaceOverViewport(ImGui::GetMainViewport()->ID, ImGui::GetMainViewport(), ImGuiDockNodeFlags_PassthruCentralNode);

			ImGui::SetNextWindowSize(ImVec2(400.0f, 300.0f), ImGuiCond_FirstUseEver);
			ImGui::Begin("Hello, Zest");
			ImGui::End();

			ImGui::Render();
			ImGui::UpdatePlatformWindows();
		} zest_EndTimerLoop(app->timer);

		zest_imgui_RenderViewport(app->imgui.main_viewport);
		ImGui::RenderPlatformWindowsDefault(NULL, &app->imgui);
	}
}

int main(int argc, char *argv[]) {
	template_app_t app = {};
	app.options = ParseOptions(argc, argv);

	if (SDL_Init(SDL_INIT_VIDEO) < 0) {
		printf("Could not initialise SDL2: %s\n", SDL_GetError());
		return 1;
	}

	zest_window_data_t window_data = zest_implsdl2_CreateWindow(50, 50, 1280, 768, 0, "Zest");
	app.device = CreateDevice(&window_data, &app.options);
	if (!app.device) {
		SDL_DestroyWindow((SDL_Window *)window_data.window_handle);
		SDL_Quit();
		return 1;
	}

	zest_create_context_info_t create_info = zest_CreateContextInfo();
	app.context = zest_CreateContext(app.device, &window_data, &create_info);
	if (!app.context) {
		printf("Could not create a Zest context\n");
		zest_DestroyDevice(app.device);
		SDL_DestroyWindow((SDL_Window *)window_data.window_handle);
		SDL_Quit();
		return 1;
	}

	InitialiseImGui(&app);
	MainLoop(&app);

	ImGui_ImplSDL2_Shutdown();
	zest_imgui_Destroy(&app.imgui);
	zest_uint validation_error_count = zest_GetValidationErrorCount(app.device);
	if (app.options.validate) {
		printf("validation errors: %u\n", validation_error_count);
	}
	zest_DestroyDevice(app.device);
	SDL_DestroyWindow((SDL_Window *)window_data.window_handle);
	SDL_Quit();
	return app.options.validate && validation_error_count > 0 ? 1 : 0;
}
