function [instances, nextPage] = kglist(type, options)
% KGLIST List the instances of one openMINDS type in the EBRAINS Knowledge Graph
%
% Syntax:
%   instances = kglist(type)
%   [instances, nextPage] = kglist(type, Name, Value)
%
% Description:
%   Lists one page of the instances of the given type in a KG space and
%   returns them as openMINDS instances. Their links are references.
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
%       Default: the "DefaultSpace" preference. "auto" picks the space the
%       space configuration names for the type.
%
%   Stage - Stage to list from: "RELEASED" (default) or "IN_PROGRESS"
%
%   FilterProperty, FilterValue - List only instances whose property
%       FilterProperty (a property name of the type, such as "familyName")
%       holds FilterValue. Give both or neither.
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
% Output Arguments:
%   instances - The instances on this page
%       Type: array of the listed type; empty when the listing is exhausted
%   nextPage - Function handle that lists the next page with the same
%       options. The offset advances by the number of nodes the KG returned
%       on this page, including any that could not be read, so a server
%       that caps the page size is paged through completely.
%
% Example:
%   [people, nextPage] = kglist("Person", Space="common", Size=20);
%   while ~isempty(people)
%       % ... process people ...
%       [people, nextPage] = nextPage();
%   end
%
% See also: kgpull, kgquery, kgsave, kgdelete

    arguments
        type (1,1) openminds.enum.Types
        options.Space (1,1) string = omkg.getpref("DefaultSpace")
        options.Stage (1,1) ebrains.kg.enum.KGStage = "RELEASED"
        options.FilterProperty (1,1) string {mustBePropertyOfType(options.FilterProperty, type)}
        options.FilterValue (1,1) string
        options.From (1,1) uint64 = 0
        options.Size (1,1) uint64
        options.Server (1,1) ebrains.kg.enum.KGServer = omkg.getpref("DefaultServer")
        options.Client (1,1) ebrains.kg.api.InstancesClient = ebrains.kg.api.InstancesClient()
    end

    omkg.internal.checkEnvironment()

    if isfield(options, "FilterProperty") ~= isfield(options, "FilterValue")
        error("OMKG:kglist:FilterIncomplete", ...
            "Give both FilterProperty and FilterValue, or neither.")
    end

    space = options.Space;
    if space == "auto"
        space = omkg.internal.util.resolveSpace(type);
    end

    request = {"stage", options.Stage, "space", space, "from", options.From, ...
        "Server", options.Server};
    if isfield(options, "Size")
        request = [request, {"size", options.Size}];
    end
    if isfield(options, "FilterProperty")
        request = [request, {"filterProperty", openminds.constant.PropertyIRIPrefix + options.FilterProperty, ...
            "filterValue", options.FilterValue}];
    end

    kgNodes = options.Client.listInstances(type, request{:});

    instances = feval(type.ClassName + ".empty");
    nextPage = @() feval(type.ClassName + ".empty");
    if isempty(kgNodes)
        return
    end
    if ~iscell(kgNodes)
        kgNodes = num2cell(kgNodes);
    end

    read = omkg.internal.KGDeserializer().deserialize(kgNodes);
    isListedType = cellfun(@(instance) isa(instance, type.ClassName), read);
    instances = [instances, read{isListedType}];

    nextOptions = options;
    nextOptions.From = options.From + numel(kgNodes);
    nextArgs = namedargs2cell(nextOptions);
    nextPage = @() kglist(type, nextArgs{:});
end

function mustBePropertyOfType(propertyName, type)
    instanceProps = string(properties(feval(type.ClassName)));
    if ~ismember(propertyName, instanceProps)
        error("OMKG:kglist:validator:InvalidPropertyName", ...
            ['FilterProperty "%s" is not a property of type "%s". ' ...
            'Use one of these property names:\n%s\n'], propertyName, ...
            string(type), strjoin("  - " + instanceProps, newline))
    end
end
