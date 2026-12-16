classdef Preferences < matlab.mixin.CustomDisplay & handle
%Preferences for the OpenMINDS-KG-Sync Toolbox
%
%       Preference name                 Description
%       -----------------------------   ---------------------------------------
%       DefaultServer       (string)  : Which KG Server to interact with.
%                                       Options: "preprod" (default) or "prod"
%       DefaultSpace        (string)  : Which KG space to interact with.
%                                       Choose an existing KG space or use
%                                       "auto" to resolve space
%                                       automatically given type.
%                                       Auto-resolving is handled by
%                                       omkg.internal.util.SpaceConfiguration
%       KgOpenMINDSVersion  (double)  : The openMINDS model version (major
%                                       version number) the KG is assumed
%                                       to use. The KG does not expose this
%                                       via an API, so it is a pinned
%                                       preference rather than something
%                                       detected at runtime. KG sync
%                                       operations refuse to run unless
%                                       the active openMINDS_MATLAB model
%                                       version matches it; switch with
%                                       openminds.selectModelVersion("vN.0").
%       ControlledInstanceCacheFolder (string) : Folder the KG to openMINDS
%                                       lookup of controlled instances is
%                                       kept in. Empty
%                                       (default) means the "omkg" folder
%                                       under userpath.
%       NewInstanceSaveMode (string)  : What kgsave does with an instance
%                                       that has no KG identifier (a blank
%                                       node identifier). "match" (default):
%                                       look for a KG instance of the same
%                                       type whose identifying properties
%                                       hold the same values, as fairgraph
%                                       does, and update it; create a new
%                                       instance only if there is none.
%                                       "create": always create a new
%                                       instance. kgsave's option of the
%                                       same name overrides it per call.

    properties (SetObservable)
        DefaultServer (1,1) ebrains.kg.enum.KGServer = "preprod"
        DefaultSpace (1,1) string = "myspace"
        KgOpenMINDSVersion (1,1) double {mustBeInteger, mustBePositive} = 4
        ControlledInstanceCacheFolder (1,1) string = ""
        NewInstanceSaveMode (1,1) string ...
            {mustBeMember(NewInstanceSaveMode, ["match", "create"])} = "match"
    end

    properties (Constant, Access = private)
        % The values are saved as a struct, not as this object, so the file
        % stays readable whatever the class is named.
        Filename = fullfile(prefdir, 'OMKGPreferences.mat')
    end

    methods (Access = private) % Constructor

        function obj = Preferences()
            if isfile(obj.Filename)
                try
                    savedValues = load(obj.Filename);
                    obj.applySavedValues(savedValues)
                catch ME
                    warning('OMKG:Preferences:NotLoaded', ...
                        'Could not load preferences from "%s", using defaults: %s', ...
                        obj.Filename, ME.message)
                end
            end
            obj.addListeners()
        end

        function save(obj)
            values = struct();
            for propertyName = reshape(string(properties(obj)), 1, [])
                values.(propertyName) = obj.(propertyName);
            end
            save(obj.Filename, '-struct', 'values');
        end

        function applySavedValues(obj, savedValues)
        % applySavedValues - Set each saved value that is still a preference
        %
        %   Assignments inside the class's own methods do not go through
        %   the subsasgn overload, so loading does not save the file again.
            for propertyName = reshape(string(fieldnames(savedValues)), 1, [])
                if ismember(propertyName, properties(obj))
                    obj.(propertyName) = savedValues.(propertyName);
                end
            end
        end
    end

    methods (Hidden)
        function reset(obj)
            mc = metaclass(obj);

            propertyList = mc.PropertyList( ~[mc.PropertyList.Constant] );
            propertyNames = string( {propertyList.Name} );
            propertyDefaultValues = {propertyList.DefaultValue};

            for i = 1:numel(propertyNames)
                obj.(propertyNames(i)) = propertyDefaultValues{i};
            end

            obj.save()
        end
    end

    methods (Sealed, Hidden) % Overrides subsasgn

        function varargout = subsasgn(obj, s, value)
            %subsasgn Override subsasgn to save preferences when they change

            numOutputs = nargout;
            varargout = cell(1, numOutputs);

            isPropertyAssigned = strcmp(s(1).type, '.') && ...
                any( strcmp(properties(obj), s(1).subs) );

            % Use the builtin subsasgn with appropriate number of outputs
            if numOutputs > 0
                [varargout{:}] = builtin('subsasgn', obj, s, value);
            else
                builtin('subsasgn', obj, s, value)
            end

            if isPropertyAssigned
                obj.save()
            end
        end
    end

    methods (Access = protected) % Overrides CustomDisplay methods

        function str = getHeader(obj)
            className = class(obj);
            helpLink = sprintf('<a href="matlab:help %s" style="font-weight:bold">%s</a>', className, 'Preferences');
            str = sprintf('%s for the OpenMINDS-KG-Sync Toolbox:\n', helpLink);
        end

        function groups = getPropertyGroups(obj)
            propNames = obj.getActivePreferenceGroup();

            s = struct();
            for i = 1:numel(propNames)
                s.(propNames{i}) = obj.(propNames{i});
            end

            groups = matlab.mixin.util.PropertyGroup(s);
        end
    end

    methods (Access = private)

        function addListeners(~)
        %createListeners Create listeners for some preferences
        end

        function propertyNames = getActivePreferenceGroup(obj)
            %getCurrentPreferenceGroup Get current preference group
            %
            %   This method returns a cell array of names of preferences that
            %   are currently active. Some preference values are dependent on
            %   the values of other preferences, and will sometimes not have an
            %   effect.
            %
            %   This method is used by the getPropertyGroups that in turn
            %   determines how the preference object will be displayed. The
            %   effect is that dependent preferences are hidden when they are
            %   not active.

            propertyNames = properties(obj);

            namesToHide = {};
            % Todo: Find hidden property names

            propertyNames = setdiff(propertyNames, namesToHide, 'stable');
        end
    end

    %% STATIC METHODS
    methods (Static, Hidden)

        function obj = getSingleton()
            %getSingleton Get singleton instance of class
            persistent objStore

            if isempty(objStore)
                objStore = omkg.internal.util.Preferences();
            end

            obj = objStore;
        end
    end
end
