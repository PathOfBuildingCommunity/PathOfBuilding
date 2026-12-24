-- Runs the real src/LaunchServer.lua (the OAuth callback server started by PoEAPI:FetchAuthToken)
-- with a fake LuaSocket, so each test can feed it the exact HTTP request lines it would receive.
describe("LaunchServer OAuth callback", function()
	local function newClient(requestLine)
		local client = { sent = nil, closed = false }
		function client:settimeout() end
		function client:receive()
			return requestLine
		end
		function client:send(data)
			self.sent = data
			return #data
		end
		function client:close()
			self.closed = true
		end
		return client
	end

	-- Loads LaunchServer.lua as LaunchSubScript would and runs it with the given incoming request lines.
	local function runServer(requestLines)
		local file = assert(io.open("LaunchServer.lua", "r"))
		local text = file:read("*a")
		file:close()

		local clients = { }
		for i, line in ipairs(requestLines) do
			clients[i] = newClient(line)
		end
		local nextClient = 0
		local server = { }
		function server:setoption() return 1 end
		function server:bind() return 1 end
		function server:listen() return 1 end
		function server:getsockname() return "127.0.0.1", 49082 end
		function server:settimeout() end
		function server:accept()
			nextClient = nextClient + 1
			assert(clients[nextClient], "test fed no more connections, server should have stopped")
			return clients[nextClient]
		end
		function server:close() end
		local fakeSocket = { tcp4 = function() return server end }

		local log = { }
		local env = setmetatable({
			ConPrintf = function(fmt, ...) log[#log + 1] = string.format(fmt, ...) end,
			Copy = function() end,
			OpenURL = function() end,
			require = function(name)
				assert.are.equals("socket", name)
				return fakeSocket
			end,
		}, { __index = _G })
		local chunk = assert(loadstring(text, "LaunchServer.lua"))
		setfenv(chunk, env)
		local results = { pcall(chunk, "https://www.pathofexile.com/oauth/authorize?client_id=pob") }
		return results, clients, log
	end

	it("returns the code and state of a valid callback", function()
		local results, clients = runServer({ "GET /?code=abc123&state=0123456789abcdef HTTP/1.1" })
		assert.True(results[1], tostring(results[2]))
		assert.are.equals("abc123", results[2])
		assert.is_nil(results[3])
		assert.are.equals("0123456789abcdef", results[4])
		assert.are.equals(49082, results[5])
		assert.truthy(clients[1].sent:find("Authentication Successful", 1, true))
	end)

	it("answers a denied callback that has error and error_description", function()
		local results, clients = runServer({ "GET /?error=access_denied&error_description=denied&state=0123456789abcdef HTTP/1.1" })
		assert.True(results[1], tostring(results[2]))
		assert.is_nil(results[2])
		assert.truthy(clients[1].sent:find("access_denied: denied", 1, true))
	end)

	it("keeps waiting after a request without code or error, then returns the real callback", function()
		local results, clients = runServer({
			"GET / HTTP/1.1",
			"GET /?code=abc123&state=0123456789abcdef HTTP/1.1",
		})
		assert.True(results[1], tostring(results[2]))
		assert.are.equals("abc123", results[2])
		assert.are.equals("0123456789abcdef", results[4])
		assert.truthy(clients[1].sent:find("404 Not Found", 1, true))
		assert.truthy(clients[2].sent:find("Authentication Successful", 1, true))
	end)

	it("answers a denied callback that has error but no error_description", function()
		local results, clients = runServer({ "GET /?error=access_denied&state=0123456789abcdef HTTP/1.1" })
		assert.True(results[1], tostring(results[2]))
		assert.is_nil(results[2])
		assert.truthy(clients[1].sent:find("Authentication Failed", 1, true))
		assert.truthy(clients[1].sent:find("<code>access_denied</code>", 1, true))
	end)
end)
