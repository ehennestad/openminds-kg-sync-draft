function [ids, log] = kgsave(openmindsInstance, options)
% KGSAVE Save openMINDS instances to EBRAINS Knowledge Graph
%
% Syntax:
%   ids = kgsave(openmindsInstance)
%   ids = kgsave(___, Name=Value)
%   [ids, log] = kgsave(___)
%
% Description:
%   Save openMINDS metadata instances to the EBRAINS Knowledge Graph. An
%   instance that has a KG identifier updates that KG instance. An instance
%   without one (a blank node identifier) is matched or created, as set by
%   NewInstanceSaveMode. Linked instances are saved first, the same way,
%   and every saved instance is given its KG identifier. An instance
%   reached more than once is written once. Instances of the openMINDS
%   instance library (controlled terms, licenses, ...) are never written:
%   links to them carry their openMINDS IRI, which the KG resolves. A new
%   instance that matches a library instance is given its openMINDS IRI and
%   is not written either, and neither are the new instances that only it
%   links to. log then has a row with the action "library", and
%   the warning OMKG:kgsave:LibraryMatchDropsValues names the local values
%   that the library instance does not hold and that are therefore not saved.
%   A match that kgsave cannot check, or that is a library instance it
%   cannot link to, stops the save with an error (see Errors).
%
%   An object that the KG embeds in a property openMINDS defines as a link
%   is written as it was read: inside the instance that holds it, and not
%   as an instance of its own. Saving it without the instance that holds it
%   writes nothing and gives the warning
%   OMKG:kgsave:EmbeddedObjectNotSaved. To store a link instead, assign a
%   new instance to the property. When the object is assigned to another
%   instance or property, that property gets a copy of it, which is saved
%   and linked like any new instance. Later saves in the session use the
%   same copy, given what changed in the object since the copy was last
%   saved: such an edit is sent as an update of the copy, and an edit of
%   the copy itself is kept. This holds for objects read in this
%   MATLAB session; in an instance loaded from a MAT file, the object is
%   saved as a new instance and linked.
%
% Input Arguments:
%   openmindsInstance - openMINDS instances to save
%       Type: openminds.Node array, or a cell array of openminds.Node
%       instances of different types, as kgpull and kglist return them
%
% Name-Value Arguments:
%   omkg.KGMetadataStore takes the same options, to save a collection.
%         - Space: Target space for new instances (default: the
%                  "DefaultSpace" preference)
%         - Server: KG server to use (default: the "DefaultServer"
%                   preference)
%         - Client: API client instance (default: new InstancesClient)
%         - SaveMode: How to handle instances that already have a KG
%                    identifier (default: Update). The mode also applies to
%                    linked instances reached from the saved instance.
%                    Update - merge with existing data. Only the
%                             properties whose value changed since the
%                             instance was read (kgpull, kglist, kgquery)
%                             or last saved in this MATLAB session are
%                             sent, and an instance with no change is not
%                             sent at all. An instance with no such record,
%                             for example one loaded from a MAT file, is
%                             sent with every property that holds a value.
%                             Empty local properties are not sent, so
%                             Update never clears a value in the KG; use
%                             Replace to clear one.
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
%                               OMKG:KGMetadataStore:AmbiguousMatch. A
%                               match that is a library instance is
%                               linked to and not written.
%                               The identifying properties per type are those
%                               of fairgraph's existence queries, listed in
%                               src/omkg/resources/defaults/identifying_properties.json;
%                               an instance whose type has none, or that
%                               leaves one empty, is created.
%                    "create" - always create a new KG instance.
%         - QueryClient: KG query API client used by "match" (default: new
%                    QueriesClient). Tests pass a mock client here.
%         - Verbose: Print a line for each instance saved (default: true)
%         - DryRun: Run the save without writing anything (default:
%                    false). The existence queries of "match" run and
%                    the Replace checks apply, and log lists the writes
%                    that would be made, with their payloads. No instance
%                    is given a new identifier, so ids holds the
%                    identifiers the instances already have. A new linked
%                    instance keeps its blank node identifier, so the
%                    payloads link to it by that identifier; in a real
%                    save they use the KG identifier the linked instance
%                    gets. A linked instance that matches a library
%                    instance is linked by its openMINDS IRI, as in a
%                    real save.
%
% Output Arguments:
%   ids - KG identifiers of saved instances
%       Type: string array
%   log - What was written: one row per instance written or matched to a
%       library instance, the linked instances included, in the order
%       written. Variables: Action ("create", "update", "replace",
%       "unchanged" for an Update with no changed property, or "library"
%       for a new instance that matches a library instance; the last two
%       send nothing), Type (openMINDS type name), Name (display name),
%       Identifier (KG IRI, or the openMINDS IRI for "library"), Space
%       (space of a created instance, "" otherwise), Matched (true when
%       NewInstanceSaveMode "match" found the instance) and Payload (the
%       JSON-LD document sent). An instance reached more than once has one
%       row. Embedded instances, and instances taken from the library, have
%       no row of their own.
%       Type: table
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
%   Underlying errors of a match with NewInstanceSaveMode "match":
%   OMKG:kgsave:LibraryCheckFailed - the matched KG instance has a type
%       with library instances, and it could not be read to check whether
%       it is one; it is not written.
%   OMKG:kgsave:UnsupportedLibraryInstance - the matched KG instance is an
%       openMINDS library instance whose IRI cannot be linked, such as one
%       with a slash in the instance name; it is not written.
%   With SaveMode Replace these are raised as they are, before any
%   instance is saved.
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
%   % See what a save would write, without writing it
%   [~, log] = kgsave(instances, DryRun=true);
%   log(:, ["Action", "Type", "Name", "Identifier"])
%
% See also: kglist, kgpull, kgdelete

    arguments
        openmindsInstance {mustBeInstances}
        options.?omkg.internal.SaveOptions
    end

    omkg.internal.checkEnvironment()

    if isempty(openmindsInstance)
        ids = string.empty();
        log = omkg.internal.KGInstanceWriter.emptyLog();
        return
    end
    if ~iscell(openmindsInstance)
        openmindsInstance = num2cell(openmindsInstance);
    end

    options = omkg.internal.resolveOptions("omkg.internal.SaveOptions", options);
    [ids, log] = omkg.internal.kg.saveInstances(reshape(openmindsInstance, 1, []), options);

    if ~nargout
        clear ids log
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
