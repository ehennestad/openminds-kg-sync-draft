function count = kgcount(type, options)
% KGCOUNT Count the instances of one openMINDS type in the EBRAINS Knowledge Graph
%
% Syntax:
%   count = kgcount(type)
%   count = kgcount(type, Name, Value)
%
% Description:
%   Returns the number of instances of the given type, in one KG space or
%   in every space the user may read, the number kglist with the same
%   options would list page by page.
%
%   Without Filter, kgcount lists one instance with the instances endpoint
%   (InstancesClient.listInstances) and reads the total the KG reports.
%
%   With Filter, kgcount runs the KG query kglist runs and counts the
%   identifiers it returns, 1000 per request, until a request returns
%   none. The query client returns only the results of a query, not the
%   total the KG reports, so a count of N matches takes ceil(N/1000) + 1
%   requests. No instance is downloaded.
%
% Input Arguments:
%   type - The openMINDS type to count, such as "Person"
%       Type: openminds.enum.Types
%
% Name-Value Arguments:
%   Space - KG space to count in
%       Type: string
%       Default: "", every space the user may read. "auto" picks the space
%       the space configuration names for the type.
%
%   Stage - Stage to count in: "RELEASED" (default) or "IN_PROGRESS"
%
%   Filter - Count only instances whose properties hold these values: a
%       struct with one field per property of the type, matched as by
%       kglist's Filter. Default: no filter.
%
%   Server - KG server. Default: the "DefaultServer" preference.
%
%   Client - KG API client, used without Filter. Default: a new
%       InstancesClient. Tests pass a mock client here.
%
%   QueryClient - KG query API client, used with Filter. Default: a new
%       QueriesClient. Tests pass a mock client here.
%
% Output Arguments:
%   count - Number of instances
%       Type: double scalar
%
% Errors:
%   OMKG:Filter:InvalidFilter - A Filter value cannot be matched in a KG
%       query (see kglist).
%   OMKG:validator:InvalidPropertyName - A Filter field is not a property
%       of the type.
%
% Example:
%   numPeople = kgcount("Person", Space="common");
%   numDoes = kgcount("Person", Space="common", Filter=struct("familyName", "Doe"));
%
% See also: kglist, kgquery

    arguments
        type (1,1) openminds.enum.Types
        options.Space (1,1) string = ""
        options.Stage (1,1) ebrains.kg.enum.KGStage = "RELEASED"
        options.Filter (1,1) struct {omkg.internal.validator.mustNameProperties(options.Filter, type)}
        options.Server (1,1) ebrains.kg.enum.KGServer = omkg.getpref("DefaultServer")
        options.Client (1,1) ebrains.kg.api.InstancesClient = ebrains.kg.api.InstancesClient()
        options.QueryClient (1,1) ebrains.kg.api.QueriesClient = ebrains.kg.api.QueriesClient()
    end

    omkg.internal.checkEnvironment()

    space = options.Space;
    if space == "auto"
        space = omkg.internal.util.resolveSpace(type);
    end

    if isfield(options, "Filter")
        count = countMatches(type, space, options);
    else
        count = readTotal(type, space, options);
    end
end

function count = readTotal(type, space, options)
% readTotal - The total the instances endpoint reports for a type
%
%   The decoded response (RawOutput=false) holds only its data array, so
%   the response text is read for its "total" field. listInstances sends
%   no space when space is "", and the KG then counts every space the
%   user may read.
    body = options.Client.listInstances(type, "stage", options.Stage, ...
        "space", space, "from", 0, "size", 1, "returnTotalResults", true, ...
        "Server", options.Server, "RawOutput", true);
    response = jsondecode(char(body));
    count = double(response.total);
end

function count = countMatches(type, space, options)
% countMatches - Count the identifiers the Filter query returns, page by page
    PAGE_SIZE = 1000;

    query = omkg.internal.kg.buildFilterQuery(type, options.Filter);

    request = {"stage", options.Stage, "size", PAGE_SIZE, "Server", options.Server};
    % A query without restrictToSpaces runs over every space the user may read.
    if space ~= ""
        request = [request, {"restrictToSpaces", space}];
    end

    count = 0;
    while true
        matches = options.QueryClient.runDynamicQuery(query, "from", count, request{:});
        if isempty(matches)
            break
        end
        count = count + numel(matches);
    end
end
