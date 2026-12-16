function ids = kgsave(openmindsInstance, kgOptions, options)
% KGSAVE Save openMINDS instances to EBRAINS Knowledge Graph
%
% Syntax:
%   ids = kgsave(openmindsInstance)
%   ids = kgsave(openmindsInstance, kgOptions)
%   ids = kgsave(openmindsInstance, kgOptions, options)
%
% Description:
%   Save openMINDS metadata instances to the EBRAINS Knowledge Graph. This
%   function handles both creating new instances and updating existing ones
%   automatically based on whether the instance already has a KG identifier.
%
% Input Arguments:
%   openmindsInstance - openMINDS schema instances to save
%       Type: openminds.Node (array)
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
%                    linked instances reached from the saved instance, and
%                    to a MetadataStore passed in through options.
%                    Update - merge with existing data. Empty local
%                             properties are not sent, so Update never
%                             clears a value in the KG.
%                    Replace - completely replace existing data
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
        openmindsInstance (1,:) openminds.Node
        kgOptions.Space (1,1) string = omkg.getpref("DefaultSpace")
        kgOptions.Server (1,1) ebrains.kg.enum.KGServer = omkg.getpref("DefaultServer")
        options.Client ebrains.kg.api.InstancesClient = ebrains.kg.api.InstancesClient()
        options.SaveMode (1,1) omkg.enum.SaveMode = omkg.enum.SaveMode.Update
        options.MetadataStore omkg.internal.KGMetadataStore
        options.Verbose (1,1) logical = true
    end

    % Check environment compatibility
    omkg.internal.checkEnvironment()

    % Validate inputs
    if isempty(openmindsInstance)
        ids = string.empty();
        return
    end

    % Configure metadata store with provided options
    if ~isfield(options, 'MetadataStore')
        serializer = omkg.internal.KGSerializer();
        metadataStore = omkg.internal.KGMetadataStore( ...
            'Serializer', serializer, ...
            'InstanceClient', options.Client, ...
            'DefaultServer', kgOptions.Server, ...
            'DefaultSpace', kgOptions.Space, ...
            'SaveMode', options.SaveMode, ...
            'Verbose', options.Verbose);
    else
        metadataStore = options.MetadataStore;
        metadataStore.SaveMode = options.SaveMode;
    end

    % Save instances and collect IDs
    numInstances = numel(openmindsInstance);
    ids = strings(1, numInstances);

    for i = 1:numInstances
        try
            ids(i) = openmindsInstance(i).save(metadataStore);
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
