function ids = kgsave(openmindsInstance, kgOptions, options)
% KGSAVE Save openMINDS instances to EBRAINS Knowledge Graph
%
% Syntax:
%   ids = kgsave(openmindsInstance)
%   ids = kgsave(openmindsInstance, kgOptions)
%   ids = kgsave(openmindsInstance, kgOptions, options)
%
% Description:
%   Save openMINDS metadata instances to the EBRAINS Knowledge Graph. An
%   instance that has a KG identifier updates that KG instance. An instance
%   without one (a blank node identifier) is matched or created, as set by
%   NewInstanceSaveMode. Linked instances are saved first, the same way,
%   and every saved instance is given its KG identifier.
%
% Input Arguments:
%   openmindsInstance - openMINDS instances to save
%       Type: openminds.Node array, or a cell array of openminds.Node
%       instances of different types, as kgpull and kglist return them
%
%   kgOptions - Knowledge Graph options (optional)
%       Fields:
%         - Space: Target space for new instances (default: from preferences)
%         - Server: KG server to use (default: from preferences)
%
%   options - Additional options (optional)
%       Fields:
%         - Client: API client instance (default: new InstancesClient)
%         - SaveMode: How to handle instances that already have a KG
%                    identifier (default: Update). The mode also applies to
%                    linked instances reached from the saved instance.
%                    Update - merge with existing data. Empty local
%                             properties are not sent, so Update never
%                             clears a value in the KG.
%                    Replace - completely replace existing data. kgsave
%                             refuses, before anything is written, to
%                             replace a KG instance whose values were not
%                             all kept when it was read in this MATLAB
%                             session (a property openMINDS does not
%                             have, empty text, a value in a form
%                             openMINDS does not accept), because the
%                             Replace would delete them. The error is
%                             OMKG:KGMetadataStore:ReplaceWouldDeleteValues.
%                             It also refuses to replace a KG instance
%                             that a local instance without a KG
%                             identifier matches (NewInstanceSaveMode
%                             "match"), because the local instance was not
%                             read from the KG and replacing would clear
%                             every value it does not hold. The error is
%                             OMKG:KGMetadataStore:ReplaceOnMatchedInstance.
%         - NewInstanceSaveMode: What to do with an instance that has no
%                    KG identifier (default: the NewInstanceSaveMode
%                    preference, "match" unless changed).
%                    "match"  - look for a KG instance of the same type
%                               whose identifying properties hold the
%                               same values, as fairgraph does, and save
%                               to it with SaveMode. Create a new instance
%                               if there is none. Several matches raise
%                               OMKG:KGMetadataStore:AmbiguousMatch. The
%                               identifying properties per type are those
%                               of fairgraph's existence queries, listed in
%                               src/omkg/resources/defaults/identifying_properties.json;
%                               an instance whose type has none, or that
%                               leaves one empty, is created.
%                    "create" - always create a new KG instance.
%         - QueryClient: KG query API client used by "match" (default: new
%                    QueriesClient). Tests pass a mock client here.
%
% Output Arguments:
%   ids - KG identifiers of saved instances
%       Type: string array
%
% Errors:
%   If an instance fails to save, kgsave raises an error with identifier
%   OMKG:kgsave:SaveFailed. Its message gives the position of the failed
%   instance in openmindsInstance ("instance 2 of 3") followed by the
%   message of the underlying error, and that underlying error is kept
%   unchanged as ME.cause{1}. Instances are saved one at a time in array
%   order and nothing is rolled back: the instances before the failed one
%   stay saved in the KG, and the instances after it are not saved.
%   OMKG:KGMetadataStore:ReplaceWouldDeleteValues and
%   OMKG:KGMetadataStore:ReplaceOnMatchedInstance (see SaveMode) are
%   raised as they are, before any instance is saved.
%
% Examples:
%   % Save a single instance
%   person = openminds.core.Person();
%   person.givenName = "John";
%   id = kgsave(person);
%
%   % Save multiple instances with custom options
%   instances = [person1, person2, person3];
%   ids = kgsave(instances, 'SaveMode', omkg.enum.SaveMode.Replace);
%
% See also: kglist, kgpull, kgdelete

    arguments
        openmindsInstance {mustBeInstances}
        kgOptions.Space (1,1) string = omkg.getpref("DefaultSpace")
        kgOptions.Server (1,1) ebrains.kg.enum.KGServer = omkg.getpref("DefaultServer")
        options.Client ebrains.kg.api.InstancesClient = ebrains.kg.api.InstancesClient()
        options.SaveMode (1,1) omkg.enum.SaveMode = omkg.enum.SaveMode.Update
        options.NewInstanceSaveMode (1,1) string ...
            {mustBeMember(options.NewInstanceSaveMode, ["match", "create"])} = omkg.getpref("NewInstanceSaveMode")
        options.QueryClient ebrains.kg.api.QueriesClient = ebrains.kg.api.QueriesClient()
        options.Verbose (1,1) logical = true
    end

    % Check environment compatibility
    omkg.internal.checkEnvironment()

    if isempty(openmindsInstance)
        ids = string.empty();
        return
    end
    if ~iscell(openmindsInstance)
        openmindsInstance = num2cell(openmindsInstance);
    end
    openmindsInstance = reshape(openmindsInstance, 1, []);

    metadataStore = omkg.internal.KGMetadataStore( ...
        'Serializer', omkg.internal.KGSerializer(), ...
        'InstanceClient', options.Client, ...
        'QueryClient', options.QueryClient, ...
        'DefaultServer', kgOptions.Server, ...
        'DefaultSpace', kgOptions.Space, ...
        'SaveMode', options.SaveMode, ...
        'NewInstanceSaveMode', options.NewInstanceSaveMode, ...
        'Verbose', options.Verbose);

    metadataStore.assertReplaceKeepsValues(openmindsInstance)

    % Save instances and collect IDs
    numInstances = numel(openmindsInstance);
    ids = strings(1, numInstances);

    for i = 1:numInstances
        try
            ids(i) = openmindsInstance{i}.save(metadataStore);
        catch ME
            saveError = MException("OMKG:kgsave:SaveFailed", ...
                "Failed to save instance %d of %d: %s", i, numInstances, ME.message);
            throw(saveError.addCause(ME))
        end
    end

    if ~nargout
        clear ids
    end
end

function mustBeInstances(value)
% mustBeInstances - Validate an openminds.Node array or a cell array of them
    isValid = isa(value, 'openminds.Node') ...
        || (iscell(value) && all(cellfun(@(item) isa(item, 'openminds.Node') && isscalar(item), value)));
    if ~isValid
        error("OMKG:kgsave:InvalidInstances", ...
            "Instances to save must be an openminds.Node array or a cell array of openminds.Node instances.")
    end
end
