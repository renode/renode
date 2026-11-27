//
// Copyright (c) 2010-2025 Antmicro
//
// This file is licensed under the MIT License.
// Full license text is available in 'licenses/MIT.txt'.
//
using System;
using System.Collections.Generic;

using Antmicro.Renode.Utilities;

namespace Antmicro.Renode.WebSockets
{
    public class WebSocketAPIBaseAttribute : Attribute
    {
        public WebSocketAPIBaseAttribute(string name)
        {
            Name = name;
        }

        public string Name;
    }

    public class WebSocketAPIActionAttribute : WebSocketAPIBaseAttribute
    {
        public WebSocketAPIActionAttribute(string action) : base(action)
        {
        }
    }

    public class WebSocketAPIEventAttribute : WebSocketAPIBaseAttribute
    {
        public WebSocketAPIEventAttribute(string eventName) : base(eventName)
        {
        }
    }

    public enum WebSocketAPIResponseStatus
    {
        SUCCESS,
        FAIL
    }

    public class WebSocketAPIResponse
    {
        public object Data;
        public string Error;
    }

    public interface IWebSocketAPIProvider : IAutoLoadType
    {
        bool Start(WebSocketAPISharedData sharedData);
    }

    public delegate void WebSocketAPIEventHandler(object eventData, WebSocketConnection connection);

    public static class WebSocketAPIUtils
    {
        public static WebSocketAPIResponse CreateActionResponse(object response, string errorMessage = null)
        {
            return new WebSocketAPIResponse
            {
                Data = response,
                Error = errorMessage
            };
        }

        public static WebSocketAPIResponse CreateEmptyActionResponse(string errorMessage = null)
        {
            return new WebSocketAPIResponse
            {
                Data = new object(),
                Error = errorMessage
            };
        }

        public static void RaiseEvent(this WebSocketAPIEventHandler webSocketEvent, object data)
        {
            webSocketEvent.Invoke(data, null);
        }

        public static void RaiseEvent(this WebSocketAPIEventHandler webSocketEvent, object data, WebSocketConnection connection)
        {
            webSocketEvent.Invoke(data, connection);
        }

        public static void RaiseEventWithoutBody(this WebSocketAPIEventHandler webSocketEvent)
        {
            webSocketEvent.Invoke(new object(), null);
        }

        public static void RaiseEventWithoutBody(this WebSocketAPIEventHandler webSocketEvent, WebSocketConnection connection)
        {
            webSocketEvent.Invoke(new object(), connection);
        }
    }

    public class WebSocketAPISharedData
    {
        public WebSocketAPISharedData(string cwd)
        {
            this.Cwd = new DefaultVariable<string>(cwd);
        }

        public void SetDefaults()
        {
            Cwd.SetDefault();
        }

        public WebSocketConnection CurrentConnection;
        public WebSocketConnection MainConnection;
        public Action ClearEmulationEvent;
        public Action NewClientConnection;
        public readonly DefaultVariable<string> Cwd;
        public readonly Dictionary<WebSocketConnection, List<string>> EventSubscriptions = new();

        public class DefaultVariable<T>
        {
            public DefaultVariable(T defaultValue)
            {
                DefaultValue = defaultValue;
                Value = defaultValue;
            }

            public void SetDefault()
            {
                Value = DefaultValue;
            }

            public T Value;
            public readonly T DefaultValue;
        }
    }
}