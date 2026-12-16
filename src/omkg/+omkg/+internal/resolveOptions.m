function options = resolveOptions(className, givenOptions)
% resolveOptions - Create an options object from given name-value arguments
%
% Syntax:
%   options = omkg.internal.resolveOptions(className, givenOptions)
%
% Description:
%   Creates an object of className, an options class such as
%   omkg.internal.PullOptions, sets the options in givenOptions, and fills
%   the options left empty with their defaults, which depend on the
%   preferences and on a new API client at the time of the call:
%
%     Server              - the "DefaultServer" preference
%     Client              - a new ebrains.kg.api.InstancesClient
%     Space               - the "DefaultSpace" preference
%     NewInstanceSaveMode - the "NewInstanceSaveMode" preference
%     QueryClient         - a new ebrains.kg.api.QueriesClient
%
% Input Arguments:
%   className    - Name of the options class
%   givenOptions - Struct of the name-value arguments given in the call,
%                  as an arguments block with options.?<className> makes it
%
% Output Arguments:
%   options - The options object

    arguments
        className (1,1) string
        givenOptions (1,1) struct
    end

    options = feval(className);
    names = fieldnames(givenOptions);
    for i = 1:numel(names)
        options.(names{i}) = givenOptions.(names{i});
    end

    if isempty(options.Server)
        options.Server = omkg.getpref("DefaultServer");
    end
    if isempty(options.Client)
        options.Client = ebrains.kg.api.InstancesClient();
    end
    if isprop(options, "Space") && isempty(options.Space)
        options.Space = omkg.getpref("DefaultSpace");
    end
    if isprop(options, "NewInstanceSaveMode") && isempty(options.NewInstanceSaveMode)
        options.NewInstanceSaveMode = omkg.getpref("NewInstanceSaveMode");
    end
    if isprop(options, "QueryClient") && isempty(options.QueryClient)
        options.QueryClient = ebrains.kg.api.QueriesClient();
    end
end
