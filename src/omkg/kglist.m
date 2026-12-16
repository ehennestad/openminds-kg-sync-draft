function [instances, nextPage] = kglist(type, options)
% KGLIST List the instances of one openMINDS type in the EBRAINS Knowledge Graph
%
% Syntax:
%   instances = kglist(type)
%   [instances, nextPage] = kglist(type, Name, Value)
%
% Description:
%   Lists one page of the instances of the given type, in every KG space
%   the user may read or in one space, and returns them as openMINDS
%   instances. Their links are references.
%
%   With Filter, only the instances whose properties hold the given
%   values are listed. kglist then runs a KG query for the identifiers of
%   the matching instances (QueriesClient.runDynamicQuery) and downloads
%   those instances in one bulk request; without Filter it lists the
%   instances directly (InstancesClient.listInstances).
%
%   Values the KG holds in a form openMINDS does not accept are changed or
%   dropped, and nodes that cannot be read are left out, as for kgpull.
%   Both are reported once per page.
%
% Input Arguments:
%   type - The openMINDS type to list, such as "Person"
%       Type: openminds.enum.Types
%
% Name-Value Arguments:
%   Space - KG space to list from
%       Type: string
%       Default: "", every space the user may read. "auto" picks the space
%       the space configuration names for the type.
%
%   Stage - Stage to list from: "RELEASED" (default) or "IN_PROGRESS"
%
%   Filter - List only instances whose properties hold these values: a
%       struct with one field per property of the type, such as
%       struct("familyName", "Doe", "givenName", "Jane"). Every field must
%       match. Each value is assigned to the property of an instance of
%       the type, so it must be a valid value of that property:
%         - Text, a number or a logical matches a value that equals it.
%           Text is compared ignoring case.
%         - A linked instance matches a link to it. It must carry a KG
%           identifier (pull or save it first) or be an openMINDS library
%           instance.
%         - An embedded instance matches an embedded instance with the
%           same identifying values (for an affiliation, the organization
%           it links to).
%         - A list matches when every item is present.
%       Default: no filter.
%
%   From - Offset of the first instance to list. Default: 0
%
%   Size - Most instances to list. Default: the KG's page size.
%
%   Server - KG server. Default: the "DefaultServer" preference.
%
%   Client - KG API client. Default: a new InstancesClient. Tests pass a
%       mock client here.
%
%   QueryClient - KG query API client, used with Filter. Default: a new
%       QueriesClient. Tests pass a mock client here.
%
% Output Arguments:
%   instances - The instances on this page
%       Type: array of the listed type; empty when the listing is exhausted
%   nextPage - Function handle that lists the next page with the same
%       options. The offset advances by the number of nodes the KG returned
%       on this page, including any that could not be read, so a server
%       that caps the page size is paged through completely.
%
% Errors:
%   OMKG:kglist:InvalidFilter - A Filter value cannot be matched in a KG
%       query: an empty value, a linked instance without a KG identifier,
%       or an embedded instance without identifying values.
%
% Example:
%   [people, nextPage] = kglist("Person", Size=20);
%   while ~isempty(people)
%       % ... process people ...
%       [people, nextPage] = nextPage();
%   end
%
%   does = kglist("Person", Space="common", Filter=struct("familyName", "Doe"));
%
% See also: kgpull, kgquery, kgsave, kgdelete

    arguments
        type (1,1) openminds.enum.Types
        options.Space (1,1) string = ""
        options.Stage (1,1) ebrains.kg.enum.KGStage = "RELEASED"
        options.Filter (1,1) struct {mustNameProperties(options.Filter, type)}
        options.From (1,1) uint64 = 0
        options.Size (1,1) uint64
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
        [kgNodes, numListed] = listMatchingNodes(type, space, options);
    else
        [kgNodes, numListed] = listNodes(type, space, options);
    end

    instances = feval(type.ClassName + ".empty");
    nextPage = @() feval(type.ClassName + ".empty");
    if numListed == 0
        return
    end

    read = omkg.internal.KGDeserializer().deserialize(kgNodes);
    isListedType = cellfun(@(instance) isa(instance, type.ClassName), read);
    instances = [instances, read{isListedType}];

    nextOptions = options;
    nextOptions.From = options.From + numListed;
    nextArgs = namedargs2cell(nextOptions);
    nextPage = @() kglist(type, nextArgs{:});
end

function [kgNodes, numListed] = listNodes(type, space, options)
% listNodes - One page of the nodes of a type, from the instances endpoint
%
%   InstancesClient.listInstances sends no space when space is "", and
%   the KG then lists every space the user may read.
    request = {"stage", options.Stage, "space", space, "from", options.From, ...
        "Server", options.Server};
    if isfield(options, "Size")
        request = [request, {"size", options.Size}];
    end

    kgNodes = options.Client.listInstances(type, request{:});
    if ~iscell(kgNodes)
        kgNodes = num2cell(kgNodes);
    end
    kgNodes = reshape(kgNodes, 1, []);
    numListed = numel(kgNodes);
end

function [kgNodes, numListed] = listMatchingNodes(type, space, options)
% listMatchingNodes - One page of the nodes of a type that match options.Filter
%
%   The query returns the identifiers of the matching instances, the way
%   kgsave's existence queries do; the instances are then downloaded in
%   one bulk request, so they arrive in the shape the instances endpoint
%   gives them.

    template = feval(type.ClassName);
    filterNames = string(fieldnames(options.Filter));
    for name = reshape(filterNames, 1, [])
        template.(name) = options.Filter.(name);
    end
    query = omkg.internal.kg.buildExistenceQuery(template, ...
        struct(char(string(type)), {filterNames}));
    if query == ""
        error("OMKG:kglist:InvalidFilter", ...
            ['The Filter cannot be matched in a KG query. Every value must ', ...
            'be non-empty, a linked instance in it must carry a KG identifier ', ...
            '(pull or save it first) or be an openMINDS library instance, and ', ...
            'an embedded instance must hold its identifying values.'])
    end

    request = {"stage", options.Stage, "from", options.From, "Server", options.Server};
    % A query without restrictToSpaces runs over every space the user may read.
    if space ~= ""
        request = [request, {"restrictToSpaces", space}];
    end
    if isfield(options, "Size")
        request = [request, {"size", options.Size}];
    end
    matches = options.QueryClient.runDynamicQuery(query, request{:});

    numListed = numel(matches);
    kgNodes = {};
    if numListed == 0
        return
    end
    if ~iscell(matches)
        matches = num2cell(matches);
    end
    identifiers = string(cellfun(@(match) char(match.x_id), matches, 'UniformOutput', false));
    kgNodes = omkg.internal.kg.downloadGraph(reshape(identifiers, 1, []), ...
        Stage=options.Stage, Server=options.Server, Client=options.Client);
end

function mustNameProperties(filter, type)
% mustNameProperties - Validate that every field of a Filter names a property of the type
    instanceProps = string(properties(feval(type.ClassName)));
    filterNames = string(fieldnames(filter));
    isProperty = ismember(filterNames, instanceProps);
    if ~all(isProperty)
        error("OMKG:kglist:validator:InvalidPropertyName", ...
            ['Filter field "%s" is not a property of type "%s". ' ...
            'Use one of these property names:\n%s\n'], ...
            filterNames(find(~isProperty, 1)), string(type), ...
            strjoin("  - " + instanceProps, newline))
    end
end
