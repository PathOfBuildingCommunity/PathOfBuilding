-- Apply the developer icon to this process's GLFW window on Windows.
local ffi = require("ffi")
ffi.cdef[[
	void *glfwGetCurrentContext(void);
	void *glfwGetWin32Window(void *window);
	int MultiByteToWideChar(unsigned int codePage, unsigned long flags, const char *source, int sourceLength, wchar_t *destination, int destinationLength);
	void *LoadImageW(void *instance, const wchar_t *name, unsigned int type, int width, int height, unsigned int flags);
	intptr_t SendMessageW(void *window, unsigned int message, uintptr_t wParam, intptr_t lParam);
	void *GetPropA(void *window, const char *name);
	int SetPropA(void *window, const char *name, void *data);
	int DestroyIcon(void *icon);
]]

return function()
	local glfw = ffi.load("glfw3")
	local user32 = ffi.load("user32")
	local kernel32 = ffi.load("kernel32")
	local window = glfw.glfwGetCurrentContext()
	if window == nil then
		ConPrintf("Dev icon: no current GLFW window")
		return
	end
	local hwnd = glfw.glfwGetWin32Window(window)
	if hwnd == nil then
		ConPrintf("Dev icon: no Windows window handle")
		return
	end
	local path = GetScriptPath() .. "/Assets/dev-instance.ico"
	local length = kernel32.MultiByteToWideChar(65001, 0, path, -1, nil, 0)
	if length == 0 then
		ConPrintf("Dev icon: cannot convert icon path")
		return
	end
	local widePath = ffi.new("wchar_t[?]", length)
	kernel32.MultiByteToWideChar(65001, 0, path, -1, widePath, length)
	for _, icon in ipairs({ { 0, 16, "PoB.DevIcon.Small" }, { 1, 32, "PoB.DevIcon.Large" } }) do
		-- Reuse the window's icon handles across F5 restarts.
		local handle = user32.GetPropA(hwnd, icon[3])
		if handle == nil then
			handle = user32.LoadImageW(nil, widePath, 1, icon[2], icon[2], 0x10)
			if handle == nil then
				ConPrintf("Dev icon: cannot load %s", path)
				return
			end
			if user32.SetPropA(hwnd, icon[3], handle) == 0 then
				user32.DestroyIcon(handle)
				ConPrintf("Dev icon: cannot retain icon handle")
				return
			end
		end
		user32.SendMessageW(hwnd, 0x80, icon[1], ffi.cast("intptr_t", handle))
	end
end
