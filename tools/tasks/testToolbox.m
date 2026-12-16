function testToolbox(varargin)
    projectRootDir = omkgsynctools.projectdir();
    matbox.installRequirements(fullfile(projectRootDir))

    % Start openMINDS on the model version the Knowledge Graph is pinned
    % to. A version switch later in the session does not replace classes
    % that are already loaded, such as the openminds.enum.Types
    % enumeration, so a session that starts on another version and
    % switches can hold classes of both versions.
    addpath(fullfile(projectRootDir, "src", "omkg"))
    openminds.startup(sprintf("v%d.0", omkg.getpref("KgOpenMINDSVersion")))

    matbox.tasks.testToolbox(projectRootDir, varargin{:}, "ExcludeTags", "LiveIntegration")
end
