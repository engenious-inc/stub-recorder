import Foundation

public struct StubResources {
	public var mappingsFile: String { "mappings.json" }
	public var responsesFolder: String { "responses" }
	public var sharedFolder: String { "Shared" }
	public var sharedLocalFolder: String { "SharedLocal" }

	let recordRoot: String
	let originalRecordRoot: String
	let playbackRoot: String
	let playbackRelativePath: String
	let scenarioName: String
	let hostName: String

	/// Returns the effective record root path based on the target environment.
	/// On a real iOS device, redirects to the UI test runner's Documents directory
	/// (StubRecorder runs inside the XCUITest runner process, not the app under test).
	/// On Simulator or macOS, returns the requested path unchanged.
	static func effectiveRecordRoot(requestedPath: String) -> String {
		#if targetEnvironment(simulator) || os(macOS)
		return requestedPath
		#else
		let docs = NSSearchPathForDirectoriesInDomains(
			.documentDirectory, .userDomainMask, true
		).first ?? NSTemporaryDirectory()
		return docs + "/StubRecorder"
		#endif
	}
	
	var recordMappingsPath: String {
		recordRoot.withPathParts([scenarioName, hostName, mappingsFile])
	}
	var recordMappingsSharedPath: String {
		recordRoot.withPathParts([sharedFolder, hostName, mappingsFile])
	}
	
	var recordMappingsSharedLocalPath: String {
		recordRoot.withPathParts([sharedLocalFolder, hostName, mappingsFile])
	}
	
	var recordResponsesPath: String {
		recordRoot.withPathParts([scenarioName, hostName, responsesFolder])
	}
	
	var recordResponsesSharedPath: String {
		recordRoot.withPathParts([sharedFolder, hostName, responsesFolder])
	}
	
	var recordResponsesSharedLocalPath: String {
		recordRoot.withPathParts([sharedLocalFolder, hostName, responsesFolder])
	}
	
	var playbackMappingsPath: String {
		playbackRoot.withPathParts([playbackRelativePath, scenarioName, hostName, mappingsFile])
	}
	
	var playbackMappingsSharedPath: String {
		playbackRoot.withPathParts([playbackRelativePath, sharedFolder, hostName, mappingsFile])
	}
	
	var playbackMappingsSharedLocalPath: String {
		playbackRoot.withPathParts([playbackRelativePath, sharedLocalFolder, hostName, mappingsFile])
	}
	
	var playbackResponsesPath: String {
		playbackRoot.withPathParts([playbackRelativePath, scenarioName, hostName, responsesFolder])
	}
	
	var playbackResponsesSharedPath: String {
		playbackRoot.withPathParts([playbackRelativePath, sharedFolder, hostName, responsesFolder])
	}

	var playbackResponsesSharedLocalPath: String {
		playbackRoot.withPathParts([playbackRelativePath, sharedLocalFolder, hostName, responsesFolder])
	}
}
